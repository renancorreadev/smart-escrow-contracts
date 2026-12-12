// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IAccessManaged} from "@openzeppelin/contracts/access/manager/IAccessManaged.sol";

import {IIdentityRegistry} from "../../../../../src/interfaces/IIdentityRegistry.sol";
import {IdentityRegistry_Base_Test} from "../IdentityRegistry.Base.t.sol";

/// @dev Mirrors revokeKyc.tree; every leaf is one test.
contract RevokeKyc_IdentityRegistry_Integration_Concrete_Test is IdentityRegistry_Base_Test {
    function test_RevertWhen_CallerLacksKycRegistrarRole() external {
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, stranger));
        vm.prank(stranger);
        registry.revokeKyc(customer);
    }

    function test_RevertWhen_AccountZero() external whenCallerHasKycRegistrarRole {
        vm.expectRevert(abi.encodeWithSelector(IIdentityRegistry.InvalidAccount.selector, address(0)));
        registry.revokeKyc(address(0));
    }

    /// @dev D91: revoking must work during an incident, while registering is blocked (traceability:
    /// test_RevokeKyc_WorksWhilePaused).
    function test_GivenSystemPaused() external whenCallerHasKycRegistrarRole whenAccountNotZero {
        registry.setKyc(customer, expiry);
        factory.setPaused(true);

        // it should emit {KycRevoked}.
        vm.expectEmit(address(registry));
        emit IIdentityRegistry.KycRevoked(customer);

        registry.revokeKyc(customer);

        // it should set the expiry to zero.
        assertEq(registry.validUntil(customer), 0);
    }

    /// @dev D104: revoking is idempotent.
    function test_GivenAccountWithoutKyc()
        external
        whenCallerHasKycRegistrarRole
        whenAccountNotZero
        givenSystemNotPaused
    {
        // it should emit {KycRevoked}.
        vm.expectEmit(address(registry));
        emit IIdentityRegistry.KycRevoked(customer);

        registry.revokeKyc(customer);

        // it should keep the expiry at zero.
        assertEq(registry.validUntil(customer), 0);
    }

    function test_GivenAccountWithKyc() external whenCallerHasKycRegistrarRole whenAccountNotZero givenSystemNotPaused {
        registry.setKyc(customer, expiry);

        // it should emit {KycRevoked}.
        vm.expectEmit(address(registry));
        emit IIdentityRegistry.KycRevoked(customer);

        registry.revokeKyc(customer);

        // it should set the expiry to zero.
        assertEq(registry.validUntil(customer), 0);
        // it should make the account unverified.
        assertFalse(registry.isVerified(customer));
    }
}
