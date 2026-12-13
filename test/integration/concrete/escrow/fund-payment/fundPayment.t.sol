// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Escrow} from "../../../../../src/Escrow.sol";
import {IEscrow} from "../../../../../src/interfaces/IEscrow.sol";
import {Roles} from "../../../../../src/libraries/Roles.sol";
import {State} from "../../../../../src/types/EscrowTypes.sol";
import {Escrow_Base_Test} from "../Escrow.Base.t.sol";

/// @dev Mirrors fundPayment.tree; every leaf is one test (D62, D78, D81, D91, D100, D133).
contract FundPayment_Escrow_Integration_Concrete_Test is Escrow_Base_Test {
    Escrow internal escrow;

    function setUp() public override {
        Escrow_Base_Test.setUp();
        escrow = _createDeal(_offChainVoucher());
    }

    /// @dev Traceability: test_FundPayment_BlockedWhenPaused (D91).
    function test_RevertGiven_SystemPaused() external {
        vm.prank(safe);
        escrowFactory.pause();
        vm.expectRevert(IEscrow.EnforcedPause.selector);
        vm.prank(brlMinter);
        escrow.fundPayment(PIX_REF);
    }

    function test_RevertWhen_CallerLacksBrlMinterRole() external {
        vm.expectRevert(abi.encodeWithSelector(IEscrow.Unauthorized.selector, attestor));
        vm.prank(attestor);
        escrow.fundPayment(PIX_REF);
    }

    /// @dev D62: a role granted with an execution delay never acts directly on a escrow.
    function test_RevertWhen_BrlMinterHasAnExecutionDelay() external {
        address delayed = makeAddr("delayedMinter");
        vm.prank(timelock);
        accessManager.grantRole(Roles.BRL_MINTER, delayed, 1 hours);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.RoleHasExecutionDelay.selector, Roles.BRL_MINTER));
        vm.prank(delayed);
        escrow.fundPayment(PIX_REF);
    }

    function test_RevertGiven_StateNotActive() external whenCallerHasRole {
        _fund(escrow);
        _attest(escrow);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.InvalidState.selector, State.Ready));
        vm.prank(brlMinter);
        escrow.fundPayment(PIX_REF);
    }

    /// @dev Boundary: exactly at the deadline it is already too late (PROP-06).
    function test_RevertWhen_AtOrAfterDeadline() external whenCallerHasRole givenStateActive {
        vm.warp(escrow.deadline());
        vm.expectRevert(abi.encodeWithSelector(IEscrow.DeadlinePassed.selector, escrow.deadline()));
        vm.prank(brlMinter);
        escrow.fundPayment(PIX_REF);
    }

    /// @dev Traceability: test_RevertWhen_FundPaymentTwice (D78, I-C15, T39). A stolen minter key mints once at most.
    function test_RevertGiven_PaymentAlreadyFunded() external whenCallerHasRole givenStateActive whenBeforeDeadline {
        _fund(escrow);
        vm.expectRevert(IEscrow.AlreadyFulfilled.selector);
        vm.prank(brlMinter);
        escrow.fundPayment(PIX_REF);
        assertEq(brl.totalSupply(), escrow.payment().amountOrId, "no second mint");
    }

    function test_RevertWhen_CommitmentEmpty()
        external
        whenCallerHasRole
        givenStateActive
        whenBeforeDeadline
        givenCounterpartPending
    {
        vm.expectRevert(IEscrow.EmptyCommitment.selector);
        vm.prank(brlMinter);
        escrow.fundPayment(bytes32(0));
    }

    function test_GivenDeliveryPending()
        external
        whenCallerHasRole
        givenStateActive
        whenBeforeDeadline
        givenCounterpartPending
    {
        uint256 amount = escrow.payment().amountOrId;
        // it should emit {PaymentFunded}.
        vm.expectEmit(address(escrow));
        emit IEscrow.PaymentFunded(escrow.escrowId(), amount, PIX_REF);

        _fund(escrow);

        // it should mint exactly the payment amount into the escrow.
        assertEq(brl.balanceOf(address(escrow)), amount);
        assertEq(brl.totalSupply(), amount);
        assertTrue(escrow.payment().fulfilled);
        // it should record the funding time.
        assertEq(escrow.paymentFundedAt(), vm.getBlockTimestamp());
        assertEq(escrow.settlementReleaseAt(), vm.getBlockTimestamp() + escrow.settlementHold());
        // it should stay Active.
        assertEq(uint8(escrow.state()), uint8(State.Active));
    }

    function test_GivenDeliveryFulfilled()
        external
        whenCallerHasRole
        givenStateActive
        whenBeforeDeadline
        givenCounterpartPending
    {
        _attest(escrow);
        // it should emit {EscrowReady}.
        vm.expectEmit(address(escrow));
        emit IEscrow.EscrowReady(escrow.escrowId());
        _fund(escrow);
        // it should move to Ready.
        assertEq(uint8(escrow.state()), uint8(State.Ready));
    }
}
