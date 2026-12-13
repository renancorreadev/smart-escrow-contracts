// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {IAccessManaged} from "@openzeppelin/contracts/access/manager/IAccessManaged.sol";

import {EscrowFactory_Base_Test} from "../EscrowFactory.Base.t.sol";

/// @dev Mirrors pause.tree; every leaf is one test (D41, D68, D94).
contract Pause_EscrowFactory_Integration_Concrete_Test is EscrowFactory_Base_Test {
    function test_RevertWhen_CallerLacksPauserRole() external {
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, stranger));
        vm.prank(stranger);
        escrowFactory.pause();
    }

    function test_RevertGiven_SystemPaused() external {
        vm.startPrank(safe);
        escrowFactory.pause();
        vm.expectRevert(PausableUpgradeable.EnforcedPause.selector);
        escrowFactory.pause();
        vm.stopPrank();
    }

    /// @dev Traceability: test_Pause_ByPauserImmediately. The Safe pauses without any delay.
    function test_GivenSystemNotPaused() external {
        uint64 before = escrowFactory.totalPausedDuration();

        // it should emit {Paused}.
        vm.expectEmit(address(escrowFactory));
        emit PausableUpgradeable.Paused(safe);
        vm.prank(safe);
        escrowFactory.pause();

        // it should pause the system immediately.
        assertTrue(escrowFactory.paused());
        // it should start counting the paused time.
        _skip(3 days);
        assertEq(escrowFactory.totalPausedDuration(), before + 3 days);
    }
}
