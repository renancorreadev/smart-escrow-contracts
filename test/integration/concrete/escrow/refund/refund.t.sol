// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Escrow} from "../../../../../src/Escrow.sol";
import {IEscrow} from "../../../../../src/interfaces/IEscrow.sol";
import {Constants} from "../../../../../src/libraries/Constants.sol";
import {AssetStandard, CounterpartKind, RefundReason, State, Voucher} from "../../../../../src/types/EscrowTypes.sol";
import {MockBlocklistToken} from "../../../../mocks/MockMaliciousAssets.sol";
import {Escrow_Base_Test} from "../Escrow.Base.t.sol";

/// @dev Mirrors refund.tree; every leaf is one test (D15, D51, D54, D55, D94, D99, D100, I-C13).
contract Refund_Escrow_Integration_Concrete_Test is Escrow_Base_Test {
    Escrow internal escrow;

    function setUp() public override {
        Escrow_Base_Test.setUp();
        escrow = _createDeal(_offChainVoucher());
    }

    /// @dev Traceability: test_RevertWhen_RefundInReady (D51). A fulfilled trade only settles.
    function test_RevertGiven_StateNeitherActiveNorDisputed() external {
        _fund(escrow);
        _attest(escrow);
        vm.warp(escrow.deadline() + 1);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.InvalidState.selector, State.Ready));
        escrow.refund();
    }

    /// @dev One second before the deadline the actions still work, so the refund does not (PROP-06).
    function test_RevertWhen_BeforeDeadline() external {
        vm.warp(escrow.deadline() - 1);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.DeadlineNotReached.selector, escrow.deadline()));
        escrow.refund();
    }

    function test_GivenPaymentFunded() external {
        _fund(escrow);
        uint256 amount = escrow.payment().amountOrId;
        vm.warp(escrow.deadline());

        // it should emit {Refunded} with reason DeadlinePassed.
        vm.expectEmit(address(escrow));
        emit IEscrow.Refunded(escrow.escrowId(), buyer, amount, RefundReason.DeadlinePassed);
        vm.prank(stranger);
        escrow.refund();

        // it should burn the BRL and report the amount paid.
        assertEq(brl.totalSupply(), 0);
        assertEq(uint8(escrow.state()), uint8(State.Refunded));
        assertEq(nft.escrowOf(uint256(escrow.escrowId())), address(0));
    }

    /// @dev Traceability: test_Refund_ReportsZeroWhenNeverFunded (D100).
    function test_GivenPaymentNeverFunded() external {
        vm.warp(escrow.deadline());
        vm.expectEmit(address(escrow));
        emit IEscrow.Refunded(escrow.escrowId(), buyer, 0, RefundReason.DeadlinePassed);
        escrow.refund();
        // it should report zero paid.
        assertEq(uint8(escrow.state()), uint8(State.Refunded));
    }

    /// @dev Traceability: test_Refund_WorksWhilePaused (D55, I-C13).
    function test_GivenSystemPaused() external {
        _fund(escrow);
        vm.prank(safe);
        escrowFactory.pause();
        vm.warp(escrow.deadline());
        escrow.refund();
        // it should refund anyway.
        assertEq(uint8(escrow.state()), uint8(State.Refunded));
        assertEq(brl.totalSupply(), 0);
    }

    /// @dev Traceability: test_Refund_SucceedsWhenDeliveryTokenBlocksSeller (D99). The refund never touches the token.
    function test_GivenDeliveryTokenBlocksTheSeller() external {
        MockBlocklistToken token = new MockBlocklistToken();
        Escrow blocked = _blocklistDeal(token);
        token.setBlocked(seller, true);
        vm.warp(blocked.deadline());

        blocked.refund();
        // it should refund anyway, leaving the return pending.
        assertEq(uint8(blocked.state()), uint8(State.Refunded));
        assertTrue(blocked.deliveryReturnPending());
        assertEq(token.balanceOf(address(blocked)), 10e18);
    }

    function test_RevertWhen_BeforeArbitrationEnd() external {
        _fund(escrow);
        _openDispute(escrow, buyer);
        uint64 endsAt = escrow.arbitrationEndsAt();
        vm.warp(endsAt - 1);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.ArbitrationPeriodActive.selector, endsAt));
        escrow.refund();
    }

    function test_WhenAtOrAfterArbitrationEnd() external {
        _fund(escrow);
        _openDispute(escrow, buyer);
        vm.warp(escrow.arbitrationEndsAt());
        // it should emit {Refunded} with reason ArbitrationExpired.
        vm.expectEmit(address(escrow));
        emit IEscrow.Refunded(escrow.escrowId(), buyer, escrow.payment().amountOrId, RefundReason.ArbitrationExpired);
        escrow.refund();
        assertEq(uint8(escrow.state()), uint8(State.Refunded));
    }

    /// @dev Traceability: test_ArbitrationDeadline_ExtendedByPause (D94). The 24 days only run while not paused.
    function test_GivenAPauseDuringTheArbitration() external {
        _fund(escrow);
        _openDispute(escrow, buyer);
        uint64 openedAt = uint64(vm.getBlockTimestamp());
        _skip(5 days);
        vm.prank(safe);
        escrowFactory.pause();
        _skip(3 days);
        vm.prank(timelock);
        escrowFactory.unpause();

        // it should push the end by the paused time.
        uint64 endsAt = escrow.arbitrationEndsAt();
        assertEq(endsAt, openedAt + Constants.ARBITRATION_PERIOD + 3 days);
        vm.warp(openedAt + Constants.ARBITRATION_PERIOD);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.ArbitrationPeriodActive.selector, endsAt));
        escrow.refund();
        vm.warp(endsAt);
        escrow.refund();
    }

    function _blocklistDeal(MockBlocklistToken token) private returns (Escrow deal_) {
        vm.prank(timelock);
        escrowFactory.setDeliveryAssetAllowed(address(token), AssetStandard.ERC20, true);
        Voucher memory v = _offChainVoucher();
        v.deliveryKind = CounterpartKind.OnChain;
        v.deliveryStandard = AssetStandard.ERC20;
        v.deliveryAsset = address(token);
        v.deliveryAmountOrId = 10e18;
        deal_ = _createWithId(v, "deal-blocklist");
        token.mint(seller, 10e18);
        vm.prank(seller);
        token.approve(address(deal_), 10e18);
        vm.prank(seller);
        deal_.depositDelivery();
    }
}
