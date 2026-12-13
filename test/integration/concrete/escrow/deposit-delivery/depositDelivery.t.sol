// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Escrow} from "../../../../../src/Escrow.sol";
import {IEscrow} from "../../../../../src/interfaces/IEscrow.sol";
import {AssetStandard, CounterpartKind, State, Voucher} from "../../../../../src/types/EscrowTypes.sol";
import {MockFeeOnTransferToken, MockLyingNft} from "../../../../mocks/MockMaliciousAssets.sol";
import {Escrow_Base_Test} from "../Escrow.Base.t.sol";

/// @dev Mirrors depositDelivery.tree; every leaf is one test (D47, D63, D92, D98, PROP-16, T26).
contract DepositDelivery_Escrow_Integration_Concrete_Test is Escrow_Base_Test {
    Escrow internal escrow;

    function setUp() public override {
        Escrow_Base_Test.setUp();
        escrow = _createDeal(_erc20Voucher());
    }

    function test_RevertGiven_SystemPaused() external {
        vm.prank(safe);
        escrowFactory.pause();
        vm.expectRevert(IEscrow.EnforcedPause.selector);
        vm.prank(seller);
        escrow.depositDelivery();
    }

    /// @dev Traceability: test_RevertWhen_DepositByNonSeller. Only the owner of the counterpart deposits it.
    function test_RevertWhen_CallerNotSeller() external {
        vm.expectRevert(abi.encodeWithSelector(IEscrow.Unauthorized.selector, buyer));
        vm.prank(buyer);
        escrow.depositDelivery();
    }

    function test_RevertGiven_StateNotActive() external {
        _deposit(escrow);
        _fund(escrow);
        vm.expectRevert(abi.encodeWithSelector(IEscrow.InvalidState.selector, State.Ready));
        vm.prank(seller);
        escrow.depositDelivery();
    }

    function test_RevertWhen_AtOrAfterDeadline() external givenStateActive {
        vm.warp(escrow.deadline());
        vm.expectRevert(abi.encodeWithSelector(IEscrow.DeadlinePassed.selector, escrow.deadline()));
        vm.prank(seller);
        escrow.depositDelivery();
    }

    function test_RevertGiven_DeliveryOffChain() external givenStateActive whenBeforeDeadline {
        Voucher memory v = _offChainVoucher();
        v.escrowId = keccak256("deal-offchain");
        Escrow offChain = _createDeal(v);
        vm.expectRevert(IEscrow.WrongCounterpartKind.selector);
        vm.prank(seller);
        offChain.depositDelivery();
    }

    function test_RevertGiven_DeliveryAlreadyDeposited() external givenStateActive whenBeforeDeadline {
        _deposit(escrow);
        vm.expectRevert(IEscrow.AlreadyFulfilled.selector);
        vm.prank(seller);
        escrow.depositDelivery();
    }

    /// @dev Traceability: testFuzz_RevertWhen_FeeOnTransferToken (concrete case; the fuzz is in the unit tests). The
    /// allowlist does not guarantee token behavior (T26); the received-balance check is the second barrier.
    function test_RevertGiven_Erc20ThatTakesAFeeOnTransfer()
        external
        givenStateActive
        whenBeforeDeadline
        givenCounterpartPending
    {
        MockFeeOnTransferToken feeToken = new MockFeeOnTransferToken(100);
        Escrow feeDeal = _dealWith(address(feeToken), AssetStandard.ERC20, 100e18, "deal-fee");
        feeToken.mint(seller, 100e18);
        vm.prank(seller);
        feeToken.approve(address(feeDeal), 100e18);

        vm.expectRevert(abi.encodeWithSelector(IEscrow.BalanceMismatch.selector, 99e18, 100e18));
        vm.prank(seller);
        feeDeal.depositDelivery();
    }

    /// @dev D98: transferFrom returning without moving the token is caught by the ownerOf check.
    function test_RevertGiven_Erc721ThatDoesNotMoveTheToken()
        external
        givenStateActive
        whenBeforeDeadline
        givenCounterpartPending
    {
        MockLyingNft lying = new MockLyingNft();
        lying.mint(seller, NFT_ID);
        Escrow lyingDeal = _dealWith(address(lying), AssetStandard.ERC721, NFT_ID, "deal-lying");

        vm.expectRevert(abi.encodeWithSelector(IEscrow.DeliveryNotReceived.selector, address(lying), NFT_ID));
        vm.prank(seller);
        lyingDeal.depositDelivery();
    }

    function test_GivenErc20Delivery() external givenStateActive whenBeforeDeadline givenCounterpartPending {
        uint256 amount = escrow.delivery().amountOrId;
        vm.prank(seller);
        deliveryToken.approve(address(escrow), amount);

        // it should emit {DeliveryDeposited}.
        vm.expectEmit(address(escrow));
        emit IEscrow.DeliveryDeposited(escrow.escrowId(), address(deliveryToken), amount);
        vm.prank(seller);
        escrow.depositDelivery();

        // it should hold exactly the delivery amount.
        assertEq(deliveryToken.balanceOf(address(escrow)), amount);
        assertTrue(escrow.delivery().fulfilled);
        // it should stay Active while the payment is pending.
        assertEq(uint8(escrow.state()), uint8(State.Active));
    }

    function test_GivenErc721Delivery() external givenStateActive whenBeforeDeadline givenCounterpartPending {
        Voucher memory v = _erc721Voucher();
        v.escrowId = keccak256("deal-erc721");
        Escrow nftDeal = _createDeal(v);
        _fund(nftDeal);
        _deposit(nftDeal);

        // it should own the token.
        assertEq(deliveryNft.ownerOf(NFT_ID), address(nftDeal));
        // it should move to Ready when the payment is funded.
        assertEq(uint8(nftDeal.state()), uint8(State.Ready));
    }

    /// @dev Allowlists `asset` and creates a deal with it as the on-chain delivery.
    function _dealWith(address asset, AssetStandard standard, uint256 amountOrId, string memory id)
        private
        returns (Escrow)
    {
        vm.prank(timelock);
        escrowFactory.setDeliveryAssetAllowed(asset, standard, true);
        Voucher memory v = _offChainVoucher();
        v.escrowId = keccak256(bytes(id));
        v.deliveryKind = CounterpartKind.OnChain;
        v.deliveryStandard = standard;
        v.deliveryAsset = asset;
        v.deliveryAmountOrId = amountOrId;
        return _createDeal(v);
    }
}
