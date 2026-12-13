// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Escrow} from "../../../../../src/Escrow.sol";
import {IEscrow} from "../../../../../src/interfaces/IEscrow.sol";
import {IReceivableNFT} from "../../../../../src/interfaces/IReceivableNFT.sol";
import {Constants} from "../../../../../src/libraries/Constants.sol";
import {State} from "../../../../../src/types/EscrowTypes.sol";
import {Escrow_Base_Test} from "../Escrow.Base.t.sol";

/// @dev Mirrors openDispute.tree; every leaf is one test (D14, D60, D92, D94, D98, D100).
contract OpenDispute_Escrow_Integration_Concrete_Test is Escrow_Base_Test {
    Escrow internal escrow;

    function setUp() public override {
        Escrow_Base_Test.setUp();
        escrow = _createDeal(_offChainVoucher());
    }

    function test_RevertGiven_SystemPaused() external {
        vm.prank(safe);
        escrowFactory.pause();
        vm.expectRevert(IEscrow.EnforcedPause.selector);
        vm.prank(buyer);
        escrow.openDispute(REASON);
    }

    /// @dev Traceability: test_RevertWhen_DisputeByHolder (D100). A receivable holder who did not negotiate cannot
    /// dispute.
    function test_RevertWhen_CallerNotAParty() external {
        address assignee = makeAddr("assignee");
        _setKyc(assignee);
        uint256 tokenId = uint256(escrow.escrowId());
        vm.prank(seller);
        nft.transferFrom(seller, assignee, tokenId);

        vm.expectRevert(abi.encodeWithSelector(IEscrow.Unauthorized.selector, assignee));
        vm.prank(assignee);
        escrow.openDispute(REASON);
    }

    /// @dev A second dispute on the same deal.
    function test_RevertGiven_StateNeitherActiveNorReady() external {
        _openDispute(escrow, buyer);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.InvalidState.selector, State.Disputed));
        vm.prank(seller);
        escrow.openDispute(REASON);
    }

    /// @dev Traceability: test_RevertWhen_DisputeAfterDeadlineInActive (D92). No dispute to dodge the refund.
    function test_RevertGiven_StateActiveAtOrAfterDeadline() external {
        vm.warp(escrow.deadline());
        vm.expectRevert(abi.encodeWithSelector(IEscrow.DeadlinePassed.selector, escrow.deadline()));
        vm.prank(buyer);
        escrow.openDispute(REASON);
    }

    function test_RevertWhen_ReasonEmpty() external {
        vm.expectRevert(IEscrow.EmptyCommitment.selector);
        vm.prank(buyer);
        escrow.openDispute(bytes32(0));
    }

    function test_WhenReasonNotEmpty() external {
        // A pause before the dispute: its time is captured, not discounted later.
        vm.prank(safe);
        escrowFactory.pause();
        _skip(2 days);
        vm.prank(timelock);
        escrowFactory.unpause();
        uint64 pausedSoFar = escrowFactory.totalPausedDuration();

        // it should emit {DisputeOpened}.
        vm.expectEmit(address(escrow));
        emit IEscrow.DisputeOpened(escrow.escrowId(), seller, REASON);
        _openDispute(escrow, seller);

        // it should move to Disputed.
        assertEq(uint8(escrow.state()), uint8(State.Disputed));
        // it should record who opened it, when, the reason and the paused time so far.
        (uint64 openedAt, address openedBy, bytes32 reason) = escrow.dispute();
        assertEq(openedAt, vm.getBlockTimestamp());
        assertEq(openedBy, seller);
        assertEq(reason, REASON);
        assertEq(escrow.arbitrationEndsAt(), openedAt + Constants.ARBITRATION_PERIOD, "earlier pause not counted");
        assertGt(pausedSoFar, 0);
        // it should lock the receivable.
        assertTrue(escrow.isReceivableTransferLocked());
        address assignee = makeAddr("assignee");
        _setKyc(assignee);
        uint256 tokenId = uint256(escrow.escrowId());
        vm.expectRevert(abi.encodeWithSelector(IReceivableNFT.ReceivableLocked.selector, tokenId));
        vm.prank(seller);
        nft.transferFrom(seller, assignee, tokenId);
    }

    /// @dev In Ready the deadline no longer matters (D51): a party can dispute at any time.
    function test_WhenReasonNotEmpty_FromReadyAfterDeadline() external {
        Escrow ready = _readyOffChainDealWithId("deal-ready");
        vm.warp(ready.deadline() + 1);
        _openDispute(ready, buyer);
        // it should accept a dispute from Ready after the deadline.
        assertEq(uint8(ready.state()), uint8(State.Disputed));
    }

    function _readyOffChainDealWithId(string memory id) private returns (Escrow ready) {
        ready = _createWithId(_offChainVoucher(), id);
        _fund(ready);
        _attest(ready);
    }
}
