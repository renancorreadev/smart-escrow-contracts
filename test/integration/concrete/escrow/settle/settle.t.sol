// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";

import {Escrow} from "../../../../../src/Escrow.sol";
import {IEscrow} from "../../../../../src/interfaces/IEscrow.sol";
import {Roles} from "../../../../../src/libraries/Roles.sol";
import {State, Voucher} from "../../../../../src/types/EscrowTypes.sol";
import {Escrow_Base_Test} from "../Escrow.Base.t.sol";

/// @dev Mirrors settle.tree; every leaf is one test (D44, D53, D64, D77, D90, D133, PROP-32).
contract Settle_Escrow_Integration_Concrete_Test is Escrow_Base_Test {
    Escrow internal escrow;

    function setUp() public override {
        Escrow_Base_Test.setUp();
        escrow = _readyOffChainDeal();
    }

    function test_RevertGiven_SystemPaused() external {
        _passHold(escrow);
        vm.prank(safe);
        escrowFactory.pause();
        vm.expectRevert(IEscrow.EnforcedPause.selector);
        vm.prank(buyer);
        escrow.settle();
    }

    /// @dev Traceability: test_RevertWhen_SettleNotReady.
    function test_RevertGiven_StateNotReady() external {
        Voucher memory v = _offChainVoucher();
        v.escrowId = keccak256("deal-active");
        Escrow active = _createDeal(v);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.InvalidState.selector, State.Active));
        vm.prank(buyer);
        active.settle();
    }

    /// @dev Traceability: test_RevertWhen_SettleDuringHold (one second before releaseAt, D133, I-C17).
    function test_RevertGiven_SettlementHoldRunning() external givenStateReady {
        uint64 releaseAt = escrow.settlementReleaseAt();
        vm.warp(releaseAt - 1);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.SettlementHoldActive.selector, releaseAt));
        vm.prank(buyer);
        escrow.settle();
    }

    /// @dev Traceability: test_RevertWhen_SettleByStranger.
    function test_RevertWhen_CallerIsNotAPartyTheHolderOrASettler() external givenStateReady givenHoldOver {
        _passHold(escrow);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.Unauthorized.selector, stranger));
        vm.prank(stranger);
        escrow.settle();
    }

    function test_RevertWhen_SettlerHasAnExecutionDelay() external givenStateReady givenHoldOver {
        _passHold(escrow);
        address delayed = makeAddr("delayedSettler");
        vm.prank(timelock);
        accessManager.grantRole(Roles.SETTLER, delayed, 1 hours);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.RoleHasExecutionDelay.selector, Roles.SETTLER));
        vm.prank(delayed);
        escrow.settle();
    }

    /// @dev Traceability: test_Settle_AtHoldEnd (exactly at releaseAt).
    function test_GivenHolderHasKyc() external givenStateReady givenHoldOver whenCallerAllowed {
        _passHold(escrow);
        uint256 amount = escrow.payment().amountOrId;
        uint256 fee = _fee(amount, escrow.feeBps());
        uint256 tokenId = uint256(escrow.escrowId());

        // it should emit {Settled} with net and fee rounded down to the cent.
        vm.expectEmit(address(escrow));
        emit IEscrow.Settled(escrow.escrowId(), seller, amount - fee, fee);
        vm.prank(buyer);
        escrow.settle();

        // it should move to Settled.
        assertEq(uint8(escrow.state()), uint8(State.Settled));
        // it should burn all the BRL and the receivable.
        assertEq(brl.balanceOf(address(escrow)), 0);
        assertEq(brl.totalSupply(), 0);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, tokenId));
        nft.ownerOf(tokenId);
        assertEq(fee, 50_000_000, "R$ 50.00 on R$ 5,000.00 at 100 bps");
    }

    /// @dev D53: each allowed caller can settle: the buyer, the seller, the holder after an assignment, the settler.
    function test_GivenHolderHasKyc_EachAllowedCaller() external givenStateReady givenHoldOver whenCallerAllowed {
        _passHold(escrow);
        address holder = assignee();
        uint256 tokenId = uint256(escrow.escrowId());
        vm.prank(seller);
        nft.transferFrom(seller, holder, tokenId);

        address[4] memory callers = [buyer, seller, holder, settler];
        for (uint256 i; i < callers.length; ++i) {
            uint256 snapshot = vm.snapshotState();
            vm.expectEmit(address(escrow));
            emit IEscrow.Settled(bytes32(tokenId), holder, 4_950_000_000, 50_000_000);
            vm.prank(callers[i]);
            escrow.settle();
            assertEq(uint8(escrow.state()), uint8(State.Settled));
            vm.revertToState(snapshot);
        }
    }

    /// @dev Traceability: test_Settle_HoldsPaymentWhenHolderLacksKyc (D44).
    function test_GivenHolderLacksKyc() external givenStateReady givenHoldOver whenCallerAllowed {
        _passHold(escrow);
        vm.prank(platformSigner);
        registry.revokeKyc(seller);
        uint256 amount = escrow.payment().amountOrId;
        uint256 fee = _fee(amount, escrow.feeBps());

        // it should emit {PaymentHeld}.
        vm.expectEmit(address(escrow));
        emit IEscrow.PaymentHeld(escrow.escrowId(), seller, amount - fee, fee);
        vm.prank(buyer);
        escrow.settle();

        // it should move to PaymentHeld.
        assertEq(uint8(escrow.state()), uint8(State.PaymentHeld));
        // it should burn only the fee and keep the net.
        assertEq(escrow.heldNetAmount(), amount - fee);
        assertEq(brl.balanceOf(address(escrow)), amount - fee);
        assertEq(brl.totalSupply(), amount - fee);
        // it should keep the receivable with the holder.
        assertEq(nft.ownerOf(uint256(escrow.escrowId())), seller);
    }

    function test_GivenErc20Delivery() external givenStateReady givenHoldOver whenCallerAllowed {
        Voucher memory v = _erc20Voucher();
        v.escrowId = keccak256("deal-erc20");
        Escrow erc20Deal = _createDeal(v);
        _fund(erc20Deal);
        _deposit(erc20Deal);
        _passHold(erc20Deal);

        vm.prank(seller);
        erc20Deal.settle();
        // it should send the delivery to the buyer.
        assertEq(deliveryToken.balanceOf(buyer), v.deliveryAmountOrId);
        assertEq(deliveryToken.balanceOf(address(erc20Deal)), 0);
    }

    /// @dev D98: in PaymentHeld the buyer still receives the delivery; only the payment to the holder is held.
    function test_GivenErc721Delivery() external givenStateReady givenHoldOver whenCallerAllowed {
        Voucher memory v = _erc721Voucher();
        v.escrowId = keccak256("deal-erc721");
        Escrow nftDeal = _createDeal(v);
        _fund(nftDeal);
        _deposit(nftDeal);
        _passHold(nftDeal);
        vm.prank(platformSigner);
        registry.revokeKyc(seller);

        vm.prank(buyer);
        nftDeal.settle();
        // it should send the token to the buyer.
        assertEq(deliveryNft.ownerOf(NFT_ID), buyer);
        assertEq(uint8(nftDeal.state()), uint8(State.PaymentHeld));
    }

    function assignee() internal returns (address account) {
        account = makeAddr("assignee");
        if (!registry.isVerified(account)) _setKyc(account);
    }
}
