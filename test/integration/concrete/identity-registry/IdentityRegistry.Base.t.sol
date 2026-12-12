// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import {IdentityRegistry} from "../../../../src/IdentityRegistry.sol";
import {Roles} from "../../../../src/libraries/Roles.sol";
import {BaseTest} from "../../../utils/BaseTest.sol";

/// @title IdentityRegistry test base
/// @notice Deploys the implementation and the ERC1967Proxy as the deployment will, binds `setKyc` and `revokeKyc` to
/// KYC_REGISTRAR (D96) and grants that role to the platform signer. Holds the BTT modifiers (bulloak --skip-modifiers).
abstract contract IdentityRegistry_Base_Test is BaseTest {
    IdentityRegistry internal implementation;
    IdentityRegistry internal registry;

    address internal kycRegistrar;
    address internal customer;
    uint64 internal expiry;

    function setUp() public virtual override {
        BaseTest.setUp();
        kycRegistrar = platformSigner;
        customer = buyer;
        expiry = uint64(vm.getBlockTimestamp() + 365 days);

        implementation = new IdentityRegistry(address(factory));
        ERC1967Proxy proxy = new ERC1967Proxy(
            address(implementation), abi.encodeCall(IdentityRegistry.initialize, (address(accessManager)))
        );
        registry = IdentityRegistry(address(proxy));
        vm.label(address(registry), "IdentityRegistry");

        _setFunctionRole(address(registry), IdentityRegistry.setKyc.selector, Roles.KYC_REGISTRAR);
        _setFunctionRole(address(registry), IdentityRegistry.revokeKyc.selector, Roles.KYC_REGISTRAR);
        _grantRole(Roles.KYC_REGISTRAR, kycRegistrar);
    }

    modifier whenCallerHasKycRegistrarRole() {
        vm.startPrank(kycRegistrar);
        _;
        vm.stopPrank();
    }

    modifier givenSystemNotPaused() {
        factory.setPaused(false);
        _;
    }

    modifier givenSystemPaused() {
        factory.setPaused(true);
        _;
    }

    modifier whenAccountNotZero() {
        _;
    }
}
