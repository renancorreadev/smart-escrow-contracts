// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IAccessManaged} from "@openzeppelin/contracts/access/manager/IAccessManaged.sol";
import {IAccessManager} from "@openzeppelin/contracts/access/manager/IAccessManager.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {ERC1967Utils} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Utils.sol";
import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";

import {IdentityRegistry} from "../../../src/IdentityRegistry.sol";
import {IIdentityRegistry} from "../../../src/interfaces/IIdentityRegistry.sol";
import {Roles} from "../../../src/libraries/Roles.sol";
import {IdentityRegistry_Base_Test} from "../../integration/concrete/identity-registry/IdentityRegistry.Base.t.sol";

/// @title IdentityRegistry unit tests
/// @notice Deployment, initialization, upgrade authorization, storage layout and the expiry rule (D72, D104).
contract IdentityRegistry_Unit_Test is IdentityRegistry_Base_Test {
    bytes32 internal constant NAMESPACE_SLOT =
        keccak256(abi.encode(uint256(keccak256("smartescrow.storage.IdentityRegistry")) - 1)) & ~bytes32(uint256(0xff));

    /* ---------------------------------------------------------------- deployment */

    function test_Constructor_SetsFactory() external view {
        assertEq(address(registry.FACTORY()), address(factory));
        assertEq(address(implementation.FACTORY()), address(factory));
    }

    function test_RevertWhen_ConstructorFactoryZero() external {
        vm.expectRevert(abi.encodeWithSelector(IIdentityRegistry.InvalidAccount.selector, address(0)));
        new IdentityRegistry(address(0));
    }

    function test_Initialize_SetsAuthority() external view {
        assertEq(registry.authority(), address(accessManager));
    }

    function test_RevertWhen_InitializeWithZeroAccessManager() external {
        vm.expectRevert(abi.encodeWithSelector(IIdentityRegistry.InvalidAccount.selector, address(0)));
        new ERC1967Proxy(address(implementation), abi.encodeCall(IdentityRegistry.initialize, (address(0))));
    }

    /// @dev ADR 0002, T25: nobody can take over the implementation by initializing it.
    function test_RevertWhen_InitializeOnImplementation() external {
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        implementation.initialize(address(accessManager));
    }

    function test_RevertWhen_InitializeTwice() external {
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        registry.initialize(stranger);
    }

    /* ---------------------------------------------------------------- upgrade (D21) */

    function test_UpgradeToAndCall_ByTimelockKeepsState() external {
        vm.prank(kycRegistrar);
        registry.setKyc(customer, expiry);

        IdentityRegistry newImplementation = new IdentityRegistry(address(factory));
        vm.prank(timelock);
        registry.upgradeToAndCall(address(newImplementation), "");

        assertEq(vm.load(address(registry), ERC1967Utils.IMPLEMENTATION_SLOT), _toBytes32(address(newImplementation)));
        assertEq(registry.validUntil(customer), expiry, "state survives the upgrade");
        assertEq(registry.authority(), address(accessManager));
    }

    function test_RevertWhen_UpgradeByStranger() external {
        IdentityRegistry newImplementation = new IdentityRegistry(address(factory));
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, stranger));
        vm.prank(stranger);
        registry.upgradeToAndCall(address(newImplementation), "");
    }

    /// @dev An operational role never upgrades: upgradeToAndCall stays on ADMIN_ROLE (the Timelock).
    function test_RevertWhen_UpgradeByKycRegistrar() external {
        IdentityRegistry newImplementation = new IdentityRegistry(address(factory));
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, kycRegistrar));
        vm.prank(kycRegistrar);
        registry.upgradeToAndCall(address(newImplementation), "");
    }

    /* ---------------------------------------------------------------- roles */

    /// @dev A KYC_REGISTRAR with an execution delay cannot act directly: the AccessManager requires the operation to be
    /// scheduled and the delay to pass first.
    function test_RevertWhen_RegistrarHasExecutionDelay() external {
        address delayedRegistrar = makeAddr("delayedRegistrar");
        vm.prank(timelock);
        accessManager.grantRole(Roles.KYC_REGISTRAR, delayedRegistrar, 1 hours);

        bytes memory data = abi.encodeCall(IdentityRegistry.setKyc, (customer, expiry));
        bytes32 operationId = accessManager.hashOperation(delayedRegistrar, address(registry), data);
        vm.expectRevert(abi.encodeWithSelector(IAccessManager.AccessManagerNotScheduled.selector, operationId));
        vm.prank(delayedRegistrar);
        registry.setKyc(customer, expiry);
    }

    /* ---------------------------------------------------------------- wrong factory address (review I-02) */

    /// @dev If the predicted FACTORY has no code, registering fails closed (the empty return data cannot be decoded)
    /// while revoking still works, because revokeKyc never reads the pause.
    function test_FactoryWithoutCode_RegisterFailsClosedRevokeWorks() external {
        IdentityRegistry orphan = IdentityRegistry(
            address(
                new ERC1967Proxy(
                    address(new IdentityRegistry(makeAddr("wrongFactory"))),
                    abi.encodeCall(IdentityRegistry.initialize, (address(accessManager)))
                )
            )
        );
        _setFunctionRole(address(orphan), IdentityRegistry.setKyc.selector, Roles.KYC_REGISTRAR);
        _setFunctionRole(address(orphan), IdentityRegistry.revokeKyc.selector, Roles.KYC_REGISTRAR);

        vm.startPrank(kycRegistrar);
        vm.expectRevert();
        orphan.setKyc(customer, expiry);
        orphan.revokeKyc(customer);
        vm.stopPrank();
        assertEq(orphan.validUntil(customer), 0);
    }

    /// @dev Without a function role mapping, restricted functions fall back to ADMIN_ROLE: a deployment that forgets to
    /// bind setKyc leaves it closed to the platform signer (fail closed), never open.
    function test_UnmappedFunction_DefaultsToAdminOnly() external {
        IdentityRegistry unmapped = IdentityRegistry(
            address(
                new ERC1967Proxy(
                    address(implementation), abi.encodeCall(IdentityRegistry.initialize, (address(accessManager)))
                )
            )
        );
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, kycRegistrar));
        vm.prank(kycRegistrar);
        unmapped.setKyc(customer, expiry);
    }

    /* ---------------------------------------------------------------- storage (ERC-7201) */

    /// @dev The expiry lives in the `smartescrow.storage.IdentityRegistry` namespace, at the mapping slot of the account.
    function test_Storage_UsesErc7201Namespace() external {
        vm.prank(kycRegistrar);
        registry.setKyc(customer, expiry);

        bytes32 entrySlot = keccak256(abi.encode(customer, NAMESPACE_SLOT));
        assertEq(uint256(vm.load(address(registry), entrySlot)), expiry);
    }

    /* ---------------------------------------------------------------- expiry rule (D72, D104) */

    /// @dev Traceability: test_Kyc_ExpiresNaturally. No transaction is needed for the KYC to expire.
    function test_Kyc_ExpiresNaturally() external {
        vm.prank(kycRegistrar);
        registry.setKyc(customer, expiry);

        vm.warp(expiry - 1);
        assertTrue(registry.isVerified(customer), "one second before the expiry");

        vm.warp(expiry);
        assertFalse(registry.isVerified(customer), "at the expiry");
        assertEq(registry.validUntil(customer), expiry, "the stored expiry does not change");
    }

    function test_IsVerified_FalseWithoutKyc() external view {
        assertFalse(registry.isVerified(stranger));
        assertEq(registry.validUntil(stranger), 0);
    }

    /// @dev Renewing or shortening replaces the expiry.
    function test_SetKyc_ReplacesExpiry() external {
        vm.startPrank(kycRegistrar);
        registry.setKyc(customer, expiry);
        registry.setKyc(customer, expiry + 30 days);
        assertEq(registry.validUntil(customer), expiry + 30 days);
        registry.setKyc(customer, uint64(vm.getBlockTimestamp() + 1));
        vm.stopPrank();
        assertEq(registry.validUntil(customer), vm.getBlockTimestamp() + 1);
    }

    /// @dev Any expiry at or before now reverts; any later one is stored as is.
    function testFuzz_SetKyc_ExpiryAroundNow(uint64 newExpiry) external {
        uint64 now_ = uint64(vm.getBlockTimestamp());
        vm.startPrank(kycRegistrar);
        if (newExpiry <= now_) {
            vm.expectRevert(abi.encodeWithSelector(IIdentityRegistry.InvalidValidUntil.selector, newExpiry));
            registry.setKyc(customer, newExpiry);
        } else {
            registry.setKyc(customer, newExpiry);
            assertEq(registry.validUntil(customer), newExpiry);
        }
        vm.stopPrank();
    }

    /// @dev isVerified is exactly `validUntil > block.timestamp`, at any later time.
    function testFuzz_IsVerified_MatchesExpiry(uint64 newExpiry, uint64 queriedAt) external {
        uint64 now_ = uint64(vm.getBlockTimestamp());
        newExpiry = uint64(bound(newExpiry, now_ + 1, type(uint64).max));
        queriedAt = uint64(bound(queriedAt, now_, type(uint64).max));

        vm.prank(kycRegistrar);
        registry.setKyc(customer, newExpiry);

        vm.warp(queriedAt);
        assertEq(registry.isVerified(customer), newExpiry > queriedAt);
    }

    function _toBytes32(address account) private pure returns (bytes32) {
        return bytes32(uint256(uint160(account)));
    }
}
