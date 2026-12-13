// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Escrow} from "../../../../../src/Escrow.sol";
import {IEscrow} from "../../../../../src/interfaces/IEscrow.sol";
import {AssetStandard, CounterpartKind, State, Voucher} from "../../../../../src/types/EscrowTypes.sol";
import {MockBlocklistToken} from "../../../../mocks/MockMaliciousAssets.sol";
import {Escrow_Base_Test} from "../Escrow.Base.t.sol";

/// @dev Mirrors withdrawReturnedDelivery.tree; every leaf is one test (D99, D105).
contract WithdrawReturnedDelivery_Escrow_Integration_Concrete_Test is Escrow_Base_Test {
    Escrow internal escrow;
    uint256 internal amount;

    /// @dev ERC-20 deal, deposited and refunded after the deadline: the return is pending.
    function setUp() public override {
        Escrow_Base_Test.setUp();
        escrow = _createDeal(_erc20Voucher());
        amount = escrow.delivery().amountOrId;
        _deposit(escrow);
        vm.warp(escrow.deadline());
        escrow.refund();
    }

    function test_RevertGiven_StateNotRefunded() external {
        Escrow active = _createWithId(_erc20Voucher(), "deal-active");
        vm.expectRevert(abi.encodeWithSelector(IEscrow.InvalidState.selector, State.Active));
        vm.prank(seller);
        active.withdrawReturnedDelivery();
    }

    function test_RevertWhen_CallerNotSeller() external {
        vm.expectRevert(abi.encodeWithSelector(IEscrow.Unauthorized.selector, buyer));
        vm.prank(buyer);
        escrow.withdrawReturnedDelivery();
    }

    /// @dev Already withdrawn, or a refund without an on-chain delivery in custody.
    function test_RevertGiven_NothingPending() external {
        vm.startPrank(seller);
        escrow.withdrawReturnedDelivery();
        vm.expectRevert(IEscrow.NothingToWithdraw.selector);
        escrow.withdrawReturnedDelivery();
        vm.stopPrank();

        Escrow offChain = _createWithId(_offChainVoucher(), "deal-offchain");
        vm.warp(offChain.deadline());
        offChain.refund();
        vm.expectRevert(IEscrow.NothingToWithdraw.selector);
        vm.prank(seller);
        offChain.withdrawReturnedDelivery();
    }

    /// @dev Traceability: test_Withdraw_StaysPendingWhenTokenReverts, test_Withdraw_StaysPendingWhenSellerBlocklisted
    /// (D105). There is no other destination, on purpose; the seller retries once the token allows it.
    function test_GivenTokenRejectsTheTransfer() external {
        MockBlocklistToken token = new MockBlocklistToken();
        vm.prank(timelock);
        escrowFactory.setDeliveryAssetAllowed(address(token), AssetStandard.ERC20, true);
        Voucher memory v = _offChainVoucher();
        v.deadline = uint64(vm.getBlockTimestamp() + 30 days);
        v.voucherDeadline = uint64(vm.getBlockTimestamp() + 1 days);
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
        vm.warp(blocked.deadline());
        blocked.refund();

        token.setBlocked(seller, true);
        vm.expectRevert(abi.encodeWithSelector(MockBlocklistToken.Blocked.selector, seller));
        vm.prank(seller);
        blocked.withdrawReturnedDelivery();
        // it should revert and keep the return pending.
        assertTrue(blocked.deliveryReturnPending());

        token.setBlocked(seller, false);
        vm.prank(seller);
        blocked.withdrawReturnedDelivery();
        assertEq(token.balanceOf(seller), 10e18);
    }

    /// @dev Traceability: test_Withdraw_WorksWhilePaused (D99).
    function test_GivenErc20Delivery() external {
        vm.prank(safe);
        escrowFactory.pause();
        uint256 before = deliveryToken.balanceOf(seller);

        // it should emit {DeliveryReturnWithdrawn}.
        vm.expectEmit(address(escrow));
        emit IEscrow.DeliveryReturnWithdrawn(escrow.escrowId(), seller, address(deliveryToken), amount);
        // it should work while paused.
        vm.prank(seller);
        escrow.withdrawReturnedDelivery();

        // it should return the tokens to the seller.
        assertEq(deliveryToken.balanceOf(seller), before + amount);
        assertEq(deliveryToken.balanceOf(address(escrow)), 0);
        // it should clear the pending return.
        assertFalse(escrow.deliveryReturnPending());
    }

    function test_GivenErc721Delivery() external {
        Voucher memory v = _erc721Voucher();
        v.deadline = uint64(vm.getBlockTimestamp() + 30 days);
        v.voucherDeadline = uint64(vm.getBlockTimestamp() + 1 days);
        Escrow nftDeal = _createWithId(v, "deal-erc721");
        _deposit(nftDeal);
        vm.warp(nftDeal.deadline());
        nftDeal.refund();

        vm.prank(seller);
        nftDeal.withdrawReturnedDelivery();
        // it should return the token to the seller.
        assertEq(deliveryNft.ownerOf(NFT_ID), seller);
    }
}
