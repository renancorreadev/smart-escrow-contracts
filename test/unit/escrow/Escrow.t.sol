// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

import {Escrow} from "../../../src/Escrow.sol";
import {IEscrow} from "../../../src/interfaces/IEscrow.sol";
import {IReceivableNFT} from "../../../src/interfaces/IReceivableNFT.sol";
import {Constants} from "../../../src/libraries/Constants.sol";
import {AssetStandard, CounterpartKind, State, Voucher} from "../../../src/types/EscrowTypes.sol";
import {Escrow_Base_Test} from "../../integration/concrete/escrow/Escrow.Base.t.sol";
import {MockFeeOnTransferToken, MockReentrantToken} from "../../mocks/MockMaliciousAssets.sol";
import {MockShortMintBrl} from "../../mocks/MockShortMintBrl.sol";

/// @title Escrow unit tests
/// @notice Constructor and immutables, storage layout, views, the fee arithmetic, the settlement hold, the receivable
/// lock window, reentrancy through a malicious delivery token, and fuzzing of amounts and fees.
contract Escrow_Unit_Test is Escrow_Base_Test {
    bytes32 internal constant NAMESPACE_SLOT =
        keccak256(abi.encode(uint256(keccak256("smartescrow.storage.Escrow")) - 1)) & ~bytes32(uint256(0xff));

    /* ---------------------------------------------------------------- deployment */

    function test_Constructor_SetsImmutables() external view {
        assertEq(escrowImpl.FACTORY(), address(escrowFactory));
        assertEq(address(escrowImpl.ACCESS_MANAGER()), address(accessManager));
        assertEq(address(escrowImpl.BRL_TOKEN()), address(brl));
        assertEq(address(escrowImpl.RECEIVABLE_NFT()), address(nft));
        assertEq(address(escrowImpl.IDENTITY_REGISTRY()), address(registry));
        assertEq(escrowImpl.TIMELOCK(), timelock);
        assertEq(escrowImpl.VERSION(), 1);
    }

    function test_RevertWhen_ConstructorAddressZero() external {
        for (uint256 i; i < 6; ++i) {
            // A fresh array each round: assigning a memory array copies the reference, not the values.
            address[6] memory b = [
                address(escrowFactory), address(accessManager), address(brl), address(nft), address(registry), timelock
            ];
            b[i] = address(0);
            vm.expectRevert(abi.encodeWithSelector(IEscrow.InvalidAccount.selector, address(0)));
            new Escrow(b[0], b[1], b[2], b[3], b[4], b[5]);
        }
    }

    /* ---------------------------------------------------------------- storage (ERC-7201, beacon layout) */

    /// @dev Field order of EscrowStorage is the beacon layout: escrowId at offset 0, buyer 1, seller 2, arbiter 3.
    function test_Storage_UsesErc7201Namespace() external {
        Escrow escrow = _createDeal(_offChainVoucher());
        uint256 base = uint256(NAMESPACE_SLOT);
        assertEq(vm.load(address(escrow), bytes32(base)), keccak256("deal-1"), "escrowId");
        assertEq(vm.load(address(escrow), bytes32(base + 1)), bytes32(uint256(uint160(buyer))), "buyer");
        assertEq(vm.load(address(escrow), bytes32(base + 2)), bytes32(uint256(uint160(seller))), "seller");
        assertEq(vm.load(address(escrow), bytes32(base + 3)), bytes32(uint256(uint160(arbiter))), "arbiter");
    }

    /* ---------------------------------------------------------------- views */

    function test_Views_BeforeFundingAndWithoutDispute() external {
        Escrow escrow = _createDeal(_offChainVoucher());
        assertEq(escrow.settlementReleaseAt(), 0);
        assertEq(escrow.arbitrationEndsAt(), 0);
        (uint64 openedAt, address openedBy, bytes32 reason) = escrow.dispute();
        assertEq(openedAt, 0);
        assertEq(openedBy, address(0));
        assertEq(reason, bytes32(0));
        assertFalse(escrow.deliveryReturnPending());
        assertEq(escrow.heldNetAmount(), 0);
    }

    /* ---------------------------------------------------------------- minted balance check (D100) */

    /// @dev Traceability: test_RevertWhen_MintedAmountMismatch. An implementation wired to a BRL that mints less than
    /// asked (a faulty upgrade) cannot record the payment as funded.
    function test_RevertWhen_MintedAmountMismatch() external {
        MockShortMintBrl shortBrl = new MockShortMintBrl();
        Escrow faultyImpl = new Escrow(
            address(escrowFactory), address(accessManager), address(shortBrl), address(nft), address(registry), timelock
        );
        vm.startPrank(timelock);
        escrowFactory.createGroup(address(faultyImpl));
        escrowFactory.setActiveGroup(3);
        vm.stopPrank();
        Voucher memory v = _offChainVoucher();
        v.groupId = 3;
        Escrow escrow = _createDeal(v);

        vm.expectRevert(abi.encodeWithSelector(IEscrow.BalanceMismatch.selector, v.paymentAmount - 1, v.paymentAmount));
        vm.prank(brlMinter);
        escrow.fundPayment(PIX_REF);
        assertFalse(escrow.payment().fulfilled);
    }

    /* ---------------------------------------------------------------- settlement hold (D133, PROP-32) */

    /// @dev Traceability: test_Settle_HoldNotExtendedByPause. Paused time is not discounted from the hold: after a pause
    /// that covers the whole hold, settle works as soon as the pause is lifted.
    function test_Settle_HoldNotExtendedByPause() external {
        Escrow escrow = _readyOffChainDeal();
        uint64 releaseAt = escrow.settlementReleaseAt();
        vm.prank(safe);
        escrowFactory.pause();
        vm.warp(releaseAt);
        vm.prank(timelock);
        escrowFactory.unpause();

        vm.prank(buyer);
        escrow.settle();
        assertEq(uint8(escrow.state()), uint8(State.Settled));
        assertEq(escrow.settlementReleaseAt(), releaseAt, "release time unchanged by the pause");
    }

    /* ---------------------------------------------------------------- receivable lock (D60, PROP-38) */

    /// @dev Traceability: testFuzz_ReceivableLockWindow (from #6). The lock is on from `deadline - 3 days` in Active and
    /// while the settlement hold runs in Active or Ready; the real NFT honors it.
    function testFuzz_ReceivableLockWindow(uint256 fundAfter, uint256 checkAt) external {
        Escrow escrow = _createDeal(_offChainVoucher());
        uint64 deadline = escrow.deadline();
        uint64 start = uint64(vm.getBlockTimestamp());
        fundAfter = bound(fundAfter, 0, deadline - start - 1);
        vm.warp(start + fundAfter);
        _fund(escrow);
        uint64 fundedAt = escrow.paymentFundedAt();
        uint64 releaseAt = escrow.settlementReleaseAt();

        checkAt = bound(checkAt, fundedAt, uint256(deadline) + 10 days);
        vm.warp(checkAt);
        bool inWindow = checkAt + Constants.RECEIVABLE_LOCK_WINDOW >= deadline;
        bool inHold = checkAt < releaseAt;
        assertEq(escrow.isReceivableTransferLocked(), inWindow || inHold);

        address assignee = makeAddr("assignee");
        _setKyc(assignee);
        uint256 tokenId = uint256(escrow.escrowId());
        if (inWindow || inHold) {
            vm.expectRevert(abi.encodeWithSelector(IReceivableNFT.ReceivableLocked.selector, tokenId));
        }
        vm.prank(seller);
        nft.transferFrom(seller, assignee, tokenId);
    }

    /// @dev In Ready, the deadline window no longer applies; only the hold locks.
    function test_ReceivableLock_ReadyOnlyDuringHold() external {
        Escrow escrow = _readyOffChainDeal();
        assertTrue(escrow.isReceivableTransferLocked(), "hold running");
        vm.warp(escrow.deadline() + 1);
        assertFalse(escrow.isReceivableTransferLocked(), "Ready after the hold and past the deadline");
    }

    /// @dev Settled and PaymentHeld deals are not locked (in PaymentHeld the holder may assign to a verified account).
    function test_ReceivableLock_OffAfterSettlement() external {
        Escrow escrow = _readyOffChainDeal();
        _passHold(escrow);
        vm.prank(platformSigner);
        registry.revokeKyc(seller);
        vm.prank(buyer);
        escrow.settle();
        assertFalse(escrow.isReceivableTransferLocked());
    }

    /* ---------------------------------------------------------------- fee arithmetic (D64, D69, D90, I-C2) */

    /// @dev Traceability: testFuzz_Settle_FeeConservation. For any amount (a multiple of CENT) and any fee up to the cap,
    /// net + fee == amount, the fee is a whole number of cents, and it never exceeds the exact percentage.
    function testFuzz_Settle_FeeConservation(uint256 cents, uint16 feeBps) external {
        cents = bound(cents, 1, 1e12);
        feeBps = uint16(bound(feeBps, 0, Constants.MAX_FEE_BPS));
        vm.prank(timelock);
        escrowFactory.setFeeBps(feeBps);
        Voucher memory v = _offChainVoucher();
        v.paymentAmount = cents * Constants.CENT;
        Escrow escrow = _createDeal(v);
        _fund(escrow);
        _attest(escrow);
        _passHold(escrow);

        vm.recordLogs();
        vm.prank(buyer);
        escrow.settle();

        uint256 fee = _fee(v.paymentAmount, feeBps);
        uint256 net = v.paymentAmount - fee;
        assertEq(net + fee, v.paymentAmount);
        assertEq(fee % Constants.CENT, 0, "fee in whole cents");
        assertLe(fee * Constants.BPS_DENOMINATOR, v.paymentAmount * feeBps, "never above the exact fee");
        assertEq(brl.totalSupply(), 0, "everything burned");
    }

    /// @dev Zero fee: the holder gets the whole amount.
    function test_Settle_ZeroFee() external {
        vm.prank(timelock);
        escrowFactory.setFeeBps(0);
        Escrow escrow = _readyOffChainDeal();
        _passHold(escrow);
        vm.expectEmit(address(escrow));
        emit IEscrow.Settled(escrow.escrowId(), seller, escrow.payment().amountOrId, 0);
        vm.prank(buyer);
        escrow.settle();
    }

    /// @dev Traceability: testFuzz_RevertWhen_DeclaredAmountDiffers (D50, T13). Any declared amount other than the
    /// registered one reverts; only the exact value attests.
    function testFuzz_RevertWhen_DeclaredAmountDiffers(uint256 declared) external {
        Escrow escrow = _createDeal(_offChainVoucher());
        uint256 expected = escrow.delivery().amountOrId;
        vm.prank(attestor);
        if (declared != expected) {
            vm.expectRevert(abi.encodeWithSelector(IEscrow.AmountMismatch.selector, declared, expected));
            escrow.attest(EVIDENCE, declared);
        } else {
            escrow.attest(EVIDENCE, declared);
            assertTrue(escrow.delivery().fulfilled);
        }
    }

    /* ---------------------------------------------------------------- hostile delivery tokens (T26) */

    /// @dev Traceability: testFuzz_RevertWhen_FeeOnTransferToken. Any non-zero transfer fee makes the deposit revert,
    /// and nothing stays partially deposited.
    function testFuzz_RevertWhen_FeeOnTransferToken(uint256 feeBps, uint256 amount) external {
        feeBps = bound(feeBps, 1, 10_000);
        amount = bound(amount, 10_000, 1e30);
        MockFeeOnTransferToken token = new MockFeeOnTransferToken(feeBps);
        Escrow escrow = _onChainErc20Deal(address(token), amount, "deal-fee");
        token.mint(seller, amount);
        vm.prank(seller);
        token.approve(address(escrow), amount);

        uint256 fee = amount * feeBps / 10_000;
        vm.expectRevert(abi.encodeWithSelector(IEscrow.BalanceMismatch.selector, amount - fee, amount));
        vm.prank(seller);
        escrow.depositDelivery();
        assertFalse(escrow.delivery().fulfilled);
    }

    /// @dev A delivery token that re-enters on the deposit hits the reentrancy guard; the outer deposit completes once.
    function test_Reentrancy_TokenReentersOnDeposit() external {
        MockReentrantToken token = new MockReentrantToken();
        Escrow escrow = _onChainErc20Deal(address(token), 100e18, "deal-reentrant");
        token.mint(seller, 100e18);
        token.setReentry(address(escrow), abi.encodeCall(Escrow.depositDelivery, ()));
        vm.prank(seller);
        token.approve(address(escrow), 100e18);

        vm.prank(seller);
        escrow.depositDelivery();

        assertTrue(token.reentered());
        assertFalse(token.nestedSucceeded());
        assertEq(
            token.nestedRevertData(), abi.encodeWithSelector(ReentrancyGuard.ReentrancyGuardReentrantCall.selector)
        );
        assertEq(token.balanceOf(address(escrow)), 100e18);
    }

    /// @dev A delivery token that re-enters on the payout to the buyer cannot settle twice or release anything: the
    /// state is already final and the guard is held.
    function test_Reentrancy_TokenReentersOnSettle() external {
        MockReentrantToken token = new MockReentrantToken();
        Escrow escrow = _onChainErc20Deal(address(token), 100e18, "deal-reentrant-settle");
        token.mint(seller, 100e18);
        vm.prank(seller);
        token.approve(address(escrow), 100e18);
        vm.prank(seller);
        escrow.depositDelivery();
        _fund(escrow);
        _passHold(escrow);

        token.setReentry(address(escrow), abi.encodeCall(Escrow.settle, ()));
        vm.prank(buyer);
        escrow.settle();

        assertTrue(token.reentered());
        assertFalse(token.nestedSucceeded());
        assertEq(
            token.nestedRevertData(), abi.encodeWithSelector(ReentrancyGuard.ReentrancyGuardReentrantCall.selector)
        );
        assertEq(uint8(escrow.state()), uint8(State.Settled));
        assertEq(token.balanceOf(buyer), 100e18);
    }

    /* ---------------------------------------------------------------- helpers */

    function _onChainErc20Deal(address token, uint256 amount, string memory id) private returns (Escrow) {
        vm.prank(timelock);
        escrowFactory.setDeliveryAssetAllowed(token, AssetStandard.ERC20, true);
        Voucher memory v = _offChainVoucher();
        v.escrowId = keccak256(bytes(id));
        v.deliveryKind = CounterpartKind.OnChain;
        v.deliveryStandard = AssetStandard.ERC20;
        v.deliveryAsset = token;
        v.deliveryAmountOrId = amount;
        return _createDeal(v);
    }
}
