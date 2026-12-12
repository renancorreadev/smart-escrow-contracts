// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IAccessManaged} from "@openzeppelin/contracts/access/manager/IAccessManaged.sol";

import {IIdentityRegistry} from "../../../../../src/interfaces/IIdentityRegistry.sol";
import {IdentityRegistry_Base_Test} from "../IdentityRegistry.Base.t.sol";

/// @dev Mirrors setKyc.tree; every leaf is one test.
contract SetKyc_IdentityRegistry_Integration_Concrete_Test is IdentityRegistry_Base_Test {
    function test_RevertWhen_CallerLacksKycRegistrarRole() external {
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, stranger));
        vm.prank(stranger);
        registry.setKyc(customer, expiry);
    }

    function test_RevertGiven_SystemPaused() external whenCallerHasKycRegistrarRole givenSystemPaused {
        vm.expectRevert(IIdentityRegistry.EnforcedPause.selector);
        registry.setKyc(customer, expiry);
    }

    function test_RevertWhen_AccountZero() external whenCallerHasKycRegistrarRole givenSystemNotPaused {
        vm.expectRevert(abi.encodeWithSelector(IIdentityRegistry.InvalidAccount.selector, address(0)));
        registry.setKyc(address(0), expiry);
    }

    function test_RevertWhen_ExpiryNotInFuture()
        external
        whenCallerHasKycRegistrarRole
        givenSystemNotPaused
        whenAccountNotZero
    {
        uint64 now_ = uint64(vm.getBlockTimestamp());
        vm.expectRevert(abi.encodeWithSelector(IIdentityRegistry.InvalidValidUntil.selector, now_));
        registry.setKyc(customer, now_);
    }

    function test_WhenExpiryInFuture() external whenCallerHasKycRegistrarRole givenSystemNotPaused whenAccountNotZero {
        // it should emit {KycSet}.
        vm.expectEmit(address(registry));
        emit IIdentityRegistry.KycSet(customer, expiry);

        registry.setKyc(customer, expiry);

        // it should store the expiry.
        assertEq(registry.validUntil(customer), expiry);
        // it should make the account verified.
        assertTrue(registry.isVerified(customer));
    }
}
