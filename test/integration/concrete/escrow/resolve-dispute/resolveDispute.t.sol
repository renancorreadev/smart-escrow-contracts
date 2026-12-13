// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Escrow} from "../../../../../src/Escrow.sol";
import {IEscrow} from "../../../../../src/interfaces/IEscrow.sol";
import {Roles} from "../../../../../src/libraries/Roles.sol";
import {
    AssetStandard,
    CounterpartKind,
    Outcome,
    RefundReason,
    State,
    Voucher
} from "../../../../../src/types/EscrowTypes.sol";
import {MockBlocklistToken} from "../../../../mocks/MockMaliciousAssets.sol";
import {Escrow_Base_Test} from "../Escrow.Base.t.sol";

/// @dev Mirrors resolveDispute.tree; every leaf is one test (D54, D67, D92, D94, D99, D100, PROP-31).
contract ResolveDispute_Escrow_Integration_Concrete_Test is Escrow_Base_Test {
    Escrow internal escrow;

    /// @dev Off-chain deal, funded but not attested, disputed by the buyer.
    function setUp() public override {
        Escrow_Base_Test.setUp();
        escrow = _createDeal(_offChainVoucher());
        _fund(escrow);
        _openDispute(escrow, buyer);
    }

    function test_RevertGiven_SystemPaused() external {
        vm.prank(safe);
        escrowFactory.pause();
        vm.expectRevert(IEscrow.EnforcedPause.selector);
        vm.prank(arbiter);
        escrow.resolveDispute(Outcome.Refund);
    }

    function test_RevertGiven_StateNotDisputed() external {
        Escrow active = _createWithId(_offChainVoucher(), "deal-active");
        vm.expectRevert(abi.encodeWithSelector(IEscrow.InvalidState.selector, State.Active));
        vm.prank(arbiter);
        active.resolveDispute(Outcome.Refund);
    }

    function test_RevertWhen_CallerNotTheArbiter() external {
        address otherArbiter = makeAddr("otherArbiter");
        _grantRole(Roles.ARBITER, otherArbiter);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.NotArbiter.selector, otherArbiter));
        vm.prank(otherArbiter);
        escrow.resolveDispute(Outcome.Refund);
    }

    /// @dev Traceability: test_RevertWhen_RevokedArbiterResolves (D67). A stolen arbiter key stops at the revocation.
    function test_RevertWhen_ArbiterLostTheRole() external {
        vm.prank(timelock);
        accessManager.revokeRole(Roles.ARBITER, arbiter);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.ArbiterRevoked.selector, arbiter));
        vm.prank(arbiter);
        escrow.resolveDispute(Outcome.Refund);
    }

    /// @dev Traceability: test_RevertWhen_ResolveAfterArbitrationPeriod (exactly at the end, D54).
    function test_RevertWhen_ArbitrationPeriodOver() external {
        uint64 endsAt = escrow.arbitrationEndsAt();
        vm.warp(endsAt);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.ArbitrationPeriodOver.selector, endsAt));
        vm.prank(arbiter);
        escrow.resolveDispute(Outcome.Refund);
    }

    /// @dev D92, PROP-23: no settlement without money in the escrow.
    function test_RevertGiven_PaymentNotFunded() external {
        Escrow unfunded = _createWithId(_offChainVoucher(), "deal-unfunded");
        _openDispute(unfunded, seller);
        vm.expectRevert(IEscrow.PaymentNotFunded.selector);
        vm.prank(arbiter);
        unfunded.resolveDispute(Outcome.DeliveryFulfilled);
    }

    /// @dev PROP-31: a dispute is not a shortcut around the settlement hold.
    function test_RevertGiven_SettlementHoldRunning() external {
        uint64 releaseAt = escrow.settlementReleaseAt();
        vm.expectRevert(abi.encodeWithSelector(IEscrow.SettlementHoldActive.selector, releaseAt));
        vm.prank(arbiter);
        escrow.resolveDispute(Outcome.DeliveryFulfilled);
    }

    function test_RevertGiven_OnChainDeliveryNotDeposited() external {
        Escrow onChain = _createWithId(_erc20Voucher(), "deal-erc20");
        _fund(onChain);
        _openDispute(onChain, buyer);
        _passHold(onChain);
        vm.expectRevert(IEscrow.DeliveryNotDeposited.selector);
        vm.prank(arbiter);
        onChain.resolveDispute(Outcome.DeliveryFulfilled);
    }

    /// @dev D100: the arbiter's decision fulfils a pending off-chain delivery and the deal settles.
    function test_GivenOffChainDeliveryPending() external {
        _passHold(escrow);
        uint256 amount = escrow.payment().amountOrId;
        uint256 fee = _fee(amount, escrow.feeBps());

        // it should emit {DisputeResolved} and {Settled}.
        vm.expectEmit(address(escrow));
        emit IEscrow.DisputeResolved(escrow.escrowId(), arbiter, Outcome.DeliveryFulfilled);
        vm.expectEmit(address(escrow));
        emit IEscrow.Settled(escrow.escrowId(), seller, amount - fee, fee);
        vm.prank(arbiter);
        escrow.resolveDispute(Outcome.DeliveryFulfilled);

        // it should fulfil the delivery by the decision.
        assertTrue(escrow.delivery().fulfilled);
        // it should settle.
        assertEq(uint8(escrow.state()), uint8(State.Settled));
        assertEq(brl.totalSupply(), 0);
    }

    function test_GivenHolderLacksKyc() external {
        _passHold(escrow);
        vm.prank(platformSigner);
        registry.revokeKyc(seller);
        vm.prank(arbiter);
        escrow.resolveDispute(Outcome.DeliveryFulfilled);
        // it should move to PaymentHeld.
        assertEq(uint8(escrow.state()), uint8(State.PaymentHeld));
    }

    function test_GivenErc20DeliveryDeposited() external {
        Voucher memory v = _erc20Voucher();
        Escrow onChain = _createWithId(v, "deal-erc20");
        _fund(onChain);
        _deposit(onChain);
        _openDispute(onChain, seller);
        _passHold(onChain);
        vm.prank(arbiter);
        onChain.resolveDispute(Outcome.DeliveryFulfilled);
        // it should send the delivery to the buyer.
        assertEq(deliveryToken.balanceOf(buyer), v.deliveryAmountOrId);
    }

    function test_WhenOutcomeRefund() external {
        Escrow onChain = _createWithId(_erc20Voucher(), "deal-erc20");
        _fund(onChain);
        _deposit(onChain);
        _openDispute(onChain, buyer);
        uint256 amount = onChain.payment().amountOrId;

        vm.expectEmit(address(onChain));
        emit IEscrow.Refunded(onChain.escrowId(), buyer, amount, RefundReason.ArbiterDecision);
        vm.prank(arbiter);
        onChain.resolveDispute(Outcome.Refund);

        // it should move to Refunded with reason ArbiterDecision.
        assertEq(uint8(onChain.state()), uint8(State.Refunded));
        // it should burn the BRL and the receivable.
        assertEq(brl.balanceOf(address(onChain)), 0);
        assertEq(nft.escrowOf(uint256(onChain.escrowId())), address(0));
        // it should leave an on-chain delivery pending for the seller.
        assertTrue(onChain.deliveryReturnPending());
        assertEq(deliveryToken.balanceOf(address(onChain)), 100e18);
    }

    /// @dev L-01 of #8: a delivery token that blocks the buyer makes settle revert; the deal leaves Ready through a
    /// dispute decided as a refund, because the refund never pushes the token. The seller pulls it back.
    function test_GivenDeliveryTokenBlocksTheBuyer() external {
        MockBlocklistToken token = new MockBlocklistToken();
        vm.prank(timelock);
        escrowFactory.setDeliveryAssetAllowed(address(token), AssetStandard.ERC20, true);
        Voucher memory v = _offChainVoucher();
        v.deliveryKind = CounterpartKind.OnChain;
        v.deliveryStandard = AssetStandard.ERC20;
        v.deliveryAsset = address(token);
        v.deliveryAmountOrId = 10e18;
        Escrow blocked = _createWithId(v, "deal-blocklist");
        token.mint(seller, 10e18);
        vm.prank(seller);
        token.approve(address(blocked), 10e18);
        vm.prank(seller);
        blocked.depositDelivery();
        _fund(blocked);
        _passHold(blocked);

        token.setBlocked(buyer, true);
        vm.expectRevert(abi.encodeWithSelector(MockBlocklistToken.Blocked.selector, buyer));
        vm.prank(seller);
        blocked.settle();

        _openDispute(blocked, seller);
        vm.prank(arbiter);
        blocked.resolveDispute(Outcome.Refund);
        assertEq(uint8(blocked.state()), uint8(State.Refunded));

        vm.prank(seller);
        blocked.withdrawReturnedDelivery();
        // it should still refund, and the seller can withdraw.
        assertEq(token.balanceOf(seller), 10e18);
    }
}
