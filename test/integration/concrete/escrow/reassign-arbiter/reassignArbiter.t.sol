// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Escrow} from "../../../../../src/Escrow.sol";
import {IEscrow} from "../../../../../src/interfaces/IEscrow.sol";
import {Roles} from "../../../../../src/libraries/Roles.sol";
import {Outcome, State} from "../../../../../src/types/EscrowTypes.sol";
import {Escrow_Base_Test} from "../Escrow.Base.t.sol";

/// @dev Mirrors reassignArbiter.tree; every leaf is one test (D67, D71, D91, D95, D97, D106).
contract ReassignArbiter_Escrow_Integration_Concrete_Test is Escrow_Base_Test {
    Escrow internal escrow;
    address internal newArbiter;

    function setUp() public override {
        Escrow_Base_Test.setUp();
        escrow = _createDeal(_offChainVoucher());
        _fund(escrow);
        _openDispute(escrow, buyer);
        newArbiter = makeAddr("newArbiter");
        _grantRole(Roles.ARBITER, newArbiter);
    }

    /// @dev Not even the Safe can reassign directly: only the Timelock, after 48 public hours (D97).
    function test_RevertWhen_CallerNotTimelock() external {
        vm.expectRevert(abi.encodeWithSelector(IEscrow.Unauthorized.selector, safe));
        vm.prank(safe);
        escrow.reassignArbiter(newArbiter);
    }

    function test_RevertGiven_StateNotDisputed() external {
        Escrow active = _createWithId(_offChainVoucher(), "deal-active");
        vm.expectRevert(abi.encodeWithSelector(IEscrow.InvalidState.selector, State.Active));
        vm.prank(timelock);
        active.reassignArbiter(newArbiter);
    }

    /// @dev D95, D106: zero, a party, the current arbiter, or an account without ARBITER (or with a delay).
    function test_RevertWhen_ReplacementInvalid() external {
        address noRole = makeAddr("noRole");
        address delayed = makeAddr("delayedArbiter");
        vm.prank(timelock);
        accessManager.grantRole(Roles.ARBITER, delayed, 1 hours);

        address[6] memory candidates = [address(0), buyer, seller, arbiter, noRole, delayed];
        vm.startPrank(timelock);
        for (uint256 i; i < candidates.length; ++i) {
            vm.expectRevert(abi.encodeWithSelector(IEscrow.InvalidArbiter.selector, candidates[i]));
            escrow.reassignArbiter(candidates[i]);
        }
        vm.stopPrank();
    }

    /// @dev Traceability: test_ReassignArbiter_DoesNotResetDeadline (D71).
    function test_WhenReplacementValid() external {
        _skip(10 days);
        uint64 endsAt = escrow.arbitrationEndsAt();
        vm.prank(safe);
        escrowFactory.pause();

        // it should emit {ArbiterReassigned}.
        vm.expectEmit(address(escrow));
        emit IEscrow.ArbiterReassigned(escrow.escrowId(), arbiter, newArbiter);
        // it should work while paused.
        vm.prank(timelock);
        escrow.reassignArbiter(newArbiter);

        // it should replace the arbiter.
        (,, address current) = escrow.parties();
        assertEq(current, newArbiter);
        // it should keep the arbitration deadline (the pause itself extends it, D94, not the reassignment).
        vm.prank(timelock);
        escrowFactory.unpause();
        assertEq(escrow.arbitrationEndsAt(), endsAt);

        // it should let the new arbiter decide.
        vm.expectRevert(abi.encodeWithSelector(IEscrow.NotArbiter.selector, arbiter));
        vm.prank(arbiter);
        escrow.resolveDispute(Outcome.Refund);
        vm.prank(newArbiter);
        escrow.resolveDispute(Outcome.Refund);
        assertEq(uint8(escrow.state()), uint8(State.Refunded));
    }
}
