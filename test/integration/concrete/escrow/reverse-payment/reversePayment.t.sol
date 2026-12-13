// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Escrow} from "../../../../../src/Escrow.sol";
import {IEscrow} from "../../../../../src/interfaces/IEscrow.sol";
import {Roles} from "../../../../../src/libraries/Roles.sol";
import {RefundReason, State} from "../../../../../src/types/EscrowTypes.sol";
import {Escrow_Base_Test} from "../Escrow.Base.t.sol";

/// @dev Mirrors reversePayment.tree; every leaf is one test (D135, PROP-34, I-C18).
contract ReversePayment_Escrow_Integration_Concrete_Test is Escrow_Base_Test {
    Escrow internal escrow;

    function setUp() public override {
        Escrow_Base_Test.setUp();
        escrow = _createDeal(_offChainVoucher());
        _fund(escrow);
    }

    /// @dev Traceability: test_RevertWhen_ReversePaymentPaused (PROP-34).
    function test_RevertGiven_SystemPaused() external {
        vm.prank(safe);
        escrowFactory.pause();
        vm.expectRevert(IEscrow.EnforcedPause.selector);
        vm.prank(paymentReverser);
        escrow.reversePayment(REVERSAL);
    }

    /// @dev Traceability: test_RevertWhen_ReversePaymentByStranger.
    function test_RevertWhen_CallerLacksPaymentReverserRole() external {
        vm.expectRevert(abi.encodeWithSelector(IEscrow.Unauthorized.selector, brlMinter));
        vm.prank(brlMinter);
        escrow.reversePayment(REVERSAL);
    }

    /// @dev Traceability: test_RevertWhen_ReversePaymentWithDelayedRole.
    function test_RevertWhen_PaymentReverserHasAnExecutionDelay() external {
        address delayed = makeAddr("delayedReverser");
        vm.prank(timelock);
        accessManager.grantRole(Roles.PAYMENT_REVERSER, delayed, 1 hours);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.RoleHasExecutionDelay.selector, Roles.PAYMENT_REVERSER));
        vm.prank(delayed);
        escrow.reversePayment(REVERSAL);
    }

    /// @dev Traceability: test_RevertWhen_ReversePaymentSettled, test_RevertWhen_ReversePaymentHeld (I-C18). A settled
    /// deal is never reversed; a later dispute is the provision risk R5.
    function test_RevertGiven_StateSettledOrPaymentHeld() external {
        _attest(escrow);
        _passHold(escrow);
        uint256 snapshot = vm.snapshotState();

        vm.prank(buyer);
        escrow.settle();
        vm.expectRevert(abi.encodeWithSelector(IEscrow.InvalidState.selector, State.Settled));
        vm.prank(paymentReverser);
        escrow.reversePayment(REVERSAL);

        vm.revertToState(snapshot);
        vm.prank(platformSigner);
        registry.revokeKyc(seller);
        vm.prank(buyer);
        escrow.settle();
        vm.expectRevert(abi.encodeWithSelector(IEscrow.InvalidState.selector, State.PaymentHeld));
        vm.prank(paymentReverser);
        escrow.reversePayment(REVERSAL);
    }

    /// @dev Traceability: test_RevertWhen_ReversePaymentNotFunded.
    function test_RevertGiven_PaymentNotFunded() external {
        Escrow unfunded = _createWithId(_offChainVoucher(), "deal-unfunded");
        vm.expectRevert(IEscrow.PaymentNotFunded.selector);
        vm.prank(paymentReverser);
        unfunded.reversePayment(REVERSAL);
    }

    function test_RevertWhen_CommitmentEmpty() external {
        vm.expectRevert(IEscrow.EmptyCommitment.selector);
        vm.prank(paymentReverser);
        escrow.reversePayment(bytes32(0));
    }

    function test_WhenCommitmentNotEmpty() external {
        uint256 amount = escrow.payment().amountOrId;
        // it should emit {PaymentReversed} then {Refunded} with reason PaymentReversed.
        vm.expectEmit(address(escrow));
        emit IEscrow.PaymentReversed(escrow.escrowId(), REVERSAL);
        vm.expectEmit(address(escrow));
        emit IEscrow.Refunded(escrow.escrowId(), buyer, amount, RefundReason.PaymentReversed);
        vm.prank(paymentReverser);
        escrow.reversePayment(REVERSAL);

        // it should burn the BRL and the receivable.
        assertEq(brl.totalSupply(), 0);
        assertEq(nft.escrowOf(uint256(escrow.escrowId())), address(0));
        assertEq(uint8(escrow.state()), uint8(State.Refunded));
    }

    /// @dev Traceability: test_ReversePayment_FromEachOpenState (Active, Ready during the hold, Ready after it,
    /// Disputed), with an on-chain delivery left pending for the seller.
    function test_WhenCommitmentNotEmpty_FromEachOpenState() external {
        // An ERC-20 deal funded and deposited is Ready, with the delivery in custody.
        Escrow readyDeal = _createWithId(_erc20Voucher(), "deal-ready");
        _fund(readyDeal);
        _deposit(readyDeal);

        Escrow[3] memory deals = [escrow, readyDeal, _disputedDeal()];
        State[3] memory states = [State.Active, State.Ready, State.Disputed];
        for (uint256 i; i < 3; ++i) {
            assertEq(uint8(deals[i].state()), uint8(states[i]));
            vm.prank(paymentReverser);
            deals[i].reversePayment(REVERSAL);
            // it should move to Refunded from each open state.
            assertEq(uint8(deals[i].state()), uint8(State.Refunded));
        }
        // it should leave an on-chain delivery pending for the seller.
        assertTrue(readyDeal.deliveryReturnPending());
        // A Ready deal after the hold is still reversible until it settles (D135).
        Escrow late = _createWithId(_offChainVoucher(), "deal-late");
        _fund(late);
        _attest(late);
        _passHold(late);
        vm.prank(paymentReverser);
        late.reversePayment(REVERSAL);
        assertEq(uint8(late.state()), uint8(State.Refunded));
    }

    function _disputedDeal() private returns (Escrow disputed) {
        disputed = _createWithId(_offChainVoucher(), "deal-disputed");
        _fund(disputed);
        _openDispute(disputed, seller);
    }
}
