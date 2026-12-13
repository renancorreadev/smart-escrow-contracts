// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {IAccessManaged} from "@openzeppelin/contracts/access/manager/IAccessManaged.sol";

import {EscrowFactory_Base_Test} from "../EscrowFactory.Base.t.sol";

/// @dev Mirrors unpause.tree; every leaf is one test (D41, D94, D97).
contract Unpause_EscrowFactory_Integration_Concrete_Test is EscrowFactory_Base_Test {
    /// @dev Traceability: test_Unpause_OnlyThroughTimelock. Not even the Safe that paused can unpause directly.
    function test_RevertWhen_CallerNotTimelock() external {
        vm.prank(safe);
        escrowFactory.pause();

        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, safe));
        vm.prank(safe);
        escrowFactory.unpause();
    }

    function test_RevertGiven_SystemNotPaused() external {
        vm.expectRevert(PausableUpgradeable.ExpectedPause.selector);
        vm.prank(timelock);
        escrowFactory.unpause();
    }

    /// @dev Traceability: test_Unpause_AccumulatesPausedTime. Two pauses add up; the time between them does not.
    function test_GivenSystemPaused() external {
        uint64 initial = escrowFactory.totalPausedDuration();

        vm.prank(safe);
        escrowFactory.pause();
        _skip(2 days);
        vm.prank(timelock);
        escrowFactory.unpause();
        _skip(10 days);

        vm.prank(safe);
        escrowFactory.pause();
        _skip(1 days);

        // it should emit {Unpaused}.
        vm.expectEmit(address(escrowFactory));
        emit PausableUpgradeable.Unpaused(timelock);
        vm.prank(timelock);
        escrowFactory.unpause();

        // it should lift the pause.
        assertFalse(escrowFactory.paused());
        // it should add the paused time to the total.
        assertEq(escrowFactory.totalPausedDuration(), initial + 3 days);
        _skip(5 days);
        assertEq(escrowFactory.totalPausedDuration(), initial + 3 days, "frozen while not paused");
    }
}
