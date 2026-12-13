// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {AccessManager} from "@openzeppelin/contracts/access/manager/AccessManager.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {Test} from "forge-std/Test.sol";

import {IdentityRegistry} from "../../src/IdentityRegistry.sol";
import {Roles} from "../../src/libraries/Roles.sol";
import {MockEscrowFactory} from "../mocks/MockEscrowFactory.sol";

/// @title IdentityRegistry symbolic properties (Halmos)
/// @notice The KYC rule holds for every expiry and every later moment (D72, D104), and only the registrar writes.
contract IdentityRegistry_Symbolic_Test is Test {
    address internal constant REGISTRAR = address(0xC1C);
    address internal constant CUSTOMER = address(0xB0B);
    MockEscrowFactory internal factory;
    IdentityRegistry internal registry;

    function setUp() public {
        factory = new MockEscrowFactory();
        AccessManager manager = new AccessManager(address(this));
        registry = IdentityRegistry(
            address(
                new ERC1967Proxy(
                    address(new IdentityRegistry(address(factory))),
                    abi.encodeCall(IdentityRegistry.initialize, (address(manager)))
                )
            )
        );
        bytes4[] memory selectors = new bytes4[](2);
        selectors[0] = IdentityRegistry.setKyc.selector;
        selectors[1] = IdentityRegistry.revokeKyc.selector;
        manager.setTargetFunctionRole(address(registry), selectors, Roles.KYC_REGISTRAR);
        manager.grantRole(Roles.KYC_REGISTRAR, REGISTRAR, 0);
        vm.warp(1_800_000_000);
    }

    /// @dev setKyc accepts exactly the future expiries, and isVerified is exactly `expiry > now` at any later time.
    function check_KycRule(uint64 expiry, uint64 queriedAt) external {
        uint64 now_ = uint64(block.timestamp);
        vm.prank(REGISTRAR);
        (bool ok,) = address(registry).call(abi.encodeCall(registry.setKyc, (CUSTOMER, expiry)));
        assert(ok == (expiry > now_));

        vm.assume(queriedAt >= now_);
        vm.warp(queriedAt);
        assert(registry.isVerified(CUSTOMER) == (ok && expiry > queriedAt));
    }

    /// @dev Registering is blocked while paused; revoking never is (D91).
    function check_PauseBlocksRegisterNotRevoke(uint64 expiry) external {
        vm.assume(expiry > block.timestamp);
        factory.setPaused(true);
        vm.prank(REGISTRAR);
        (bool setOk,) = address(registry).call(abi.encodeCall(registry.setKyc, (CUSTOMER, expiry)));
        vm.prank(REGISTRAR);
        (bool revokeOk,) = address(registry).call(abi.encodeCall(registry.revokeKyc, (CUSTOMER)));
        assert(!setOk && revokeOk);
    }

    /// @dev No account other than the registrar writes the KYC.
    function check_OnlyTheRegistrarWrites(address caller, uint64 expiry) external {
        vm.assume(caller != REGISTRAR);
        vm.prank(caller);
        (bool ok,) = address(registry).call(abi.encodeCall(registry.setKyc, (CUSTOMER, expiry)));
        assert(!ok);
        assert(registry.validUntil(CUSTOMER) == 0);
    }
}
