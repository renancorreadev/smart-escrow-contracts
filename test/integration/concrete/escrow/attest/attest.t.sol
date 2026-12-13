// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Escrow} from "../../../../../src/Escrow.sol";
import {IEscrow} from "../../../../../src/interfaces/IEscrow.sol";
import {Roles} from "../../../../../src/libraries/Roles.sol";
import {State, Voucher} from "../../../../../src/types/EscrowTypes.sol";
import {Escrow_Base_Test} from "../Escrow.Base.t.sol";

/// @dev Mirrors attest.tree; every leaf is one test (D40, D50, D62, D91, I-C10).
contract Attest_Escrow_Integration_Concrete_Test is Escrow_Base_Test {
    Escrow internal escrow;
    uint256 internal declared;

    function setUp() public override {
        Escrow_Base_Test.setUp();
        escrow = _createDeal(_offChainVoucher());
        declared = escrow.delivery().amountOrId;
    }

    /// @dev Traceability: test_Attest_BlockedWhenPaused (D91).
    function test_RevertGiven_SystemPaused() external {
        vm.prank(safe);
        escrowFactory.pause();
        vm.expectRevert(IEscrow.EnforcedPause.selector);
        vm.prank(attestor);
        escrow.attest(EVIDENCE, declared);
    }

    function test_RevertWhen_CallerLacksAttestorRole() external {
        vm.expectRevert(abi.encodeWithSelector(IEscrow.Unauthorized.selector, brlMinter));
        vm.prank(brlMinter);
        escrow.attest(EVIDENCE, declared);
    }

    function test_RevertWhen_AttestorHasAnExecutionDelay() external {
        address delayed = makeAddr("delayedAttestor");
        vm.prank(timelock);
        accessManager.grantRole(Roles.ATTESTOR, delayed, 1 hours);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.RoleHasExecutionDelay.selector, Roles.ATTESTOR));
        vm.prank(delayed);
        escrow.attest(EVIDENCE, declared);
    }

    function test_RevertGiven_StateNotActive() external whenCallerHasRole {
        _fund(escrow);
        _attest(escrow);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.InvalidState.selector, State.Ready));
        vm.prank(attestor);
        escrow.attest(EVIDENCE, declared);
    }

    function test_RevertWhen_AtOrAfterDeadline() external whenCallerHasRole givenStateActive {
        vm.warp(escrow.deadline());
        vm.expectRevert(abi.encodeWithSelector(IEscrow.DeadlinePassed.selector, escrow.deadline()));
        vm.prank(attestor);
        escrow.attest(EVIDENCE, declared);
    }

    /// @dev Traceability: test_RevertWhen_AttestOnChainDelivery (I-C10).
    function test_RevertGiven_DeliveryOnChain() external whenCallerHasRole givenStateActive whenBeforeDeadline {
        Escrow onChain = _createDeal(_erc20VoucherWithId(keccak256("deal-erc20")));
        uint256 amount = onChain.delivery().amountOrId;
        vm.expectRevert(IEscrow.WrongCounterpartKind.selector);
        vm.prank(attestor);
        onChain.attest(EVIDENCE, amount);
    }

    function test_RevertGiven_DeliveryAlreadyAttested() external whenCallerHasRole givenStateActive whenBeforeDeadline {
        _attest(escrow);
        vm.expectRevert(IEscrow.AlreadyFulfilled.selector);
        vm.prank(attestor);
        escrow.attest(EVIDENCE, declared);
    }

    function test_RevertWhen_CommitmentEmpty()
        external
        whenCallerHasRole
        givenStateActive
        whenBeforeDeadline
        givenCounterpartPending
    {
        vm.expectRevert(IEscrow.EmptyCommitment.selector);
        vm.prank(attestor);
        escrow.attest(bytes32(0), declared);
    }

    /// @dev D50: a lower declared amount (to dodge the maker-checker threshold) reverts.
    function test_RevertWhen_DeclaredAmountDiffers()
        external
        whenCallerHasRole
        givenStateActive
        whenBeforeDeadline
        givenCounterpartPending
    {
        vm.expectRevert(abi.encodeWithSelector(IEscrow.AmountMismatch.selector, declared - 1, declared));
        vm.prank(attestor);
        escrow.attest(EVIDENCE, declared - 1);
    }

    function test_GivenPaymentPending()
        external
        whenCallerHasRole
        givenStateActive
        whenBeforeDeadline
        givenCounterpartPending
    {
        // it should emit {CounterpartAttested}.
        vm.expectEmit(address(escrow));
        emit IEscrow.CounterpartAttested(escrow.escrowId(), EVIDENCE, declared);
        _attest(escrow);
        // it should mark the delivery fulfilled with the evidence commitment.
        assertTrue(escrow.delivery().fulfilled);
        assertEq(escrow.delivery().evidenceCommitment, EVIDENCE);
        // it should stay Active.
        assertEq(uint8(escrow.state()), uint8(State.Active));
    }

    function test_GivenPaymentFunded()
        external
        whenCallerHasRole
        givenStateActive
        whenBeforeDeadline
        givenCounterpartPending
    {
        _fund(escrow);
        vm.expectEmit(address(escrow));
        emit IEscrow.EscrowReady(escrow.escrowId());
        _attest(escrow);
        // it should move to Ready.
        assertEq(uint8(escrow.state()), uint8(State.Ready));
    }

    function _erc20VoucherWithId(bytes32 id) private view returns (Voucher memory v) {
        v = _erc20Voucher();
        v.escrowId = id;
    }
}
