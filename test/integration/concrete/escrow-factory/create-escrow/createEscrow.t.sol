// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";

import {IEscrowFactory} from "../../../../../src/interfaces/IEscrowFactory.sol";
import {Constants} from "../../../../../src/libraries/Constants.sol";
import {Roles} from "../../../../../src/libraries/Roles.sol";
import {AssetStandard, CounterpartKind, Voucher, VoucherStatus} from "../../../../../src/types/EscrowTypes.sol";
import {MockERC1271Wallet} from "../../../../mocks/MockERC1271Wallet.sol";
import {MockEscrowImplementation} from "../../../../mocks/MockEscrowImplementation.sol";
import {EscrowFactory_Base_Test} from "../EscrowFactory.Base.t.sol";

/// @dev Mirrors createEscrow.tree; every leaf is one test (C00–C16 of create-escrow.md).
contract CreateEscrow_EscrowFactory_Integration_Concrete_Test is EscrowFactory_Base_Test {
    /// @dev C00, D91.
    function test_RevertGiven_SystemPaused() external {
        vm.prank(safe);
        escrowFactory.pause();
        _expectCreateRevert(_voucher(), abi.encodeWithSelector(PausableUpgradeable.EnforcedPause.selector));
    }

    /// @dev C01, D46. Traceability: test_RevertWhen_FrontRunnerUsesVoucher. Copying the voucher and both signatures
    /// from the mempool does not help: only the buyer can submit.
    function test_RevertWhen_CallerNotBuyer() external givenSystemNotPaused {
        Voucher memory v = _voucher();
        bytes memory approverSig = _approverSig(v);
        bytes memory sellerSig = _sellerSig(v);
        vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.NotBuyer.selector, stranger));
        vm.prank(stranger);
        escrowFactory.createEscrow(v, approverSig, sellerSig);
    }

    /// @dev C02, D61: at the voucher deadline itself the voucher is already expired.
    function test_RevertWhen_VoucherExpired() external givenSystemNotPaused whenCallerIsBuyer {
        Voucher memory v = _voucher();
        vm.warp(v.voucherDeadline);
        _expectCreateRevert(v, abi.encodeWithSelector(IEscrowFactory.VoucherExpired.selector, v.voucherDeadline));
    }

    /// @dev C03, I-C9: each escrowId creates at most one deal.
    function test_RevertGiven_VoucherUsed() external givenSystemNotPaused whenCallerIsBuyer whenVoucherNotExpired {
        Voucher memory v = _voucher();
        _create(v);
        _expectCreateRevert(v, abi.encodeWithSelector(IEscrowFactory.VoucherAlreadyUsed.selector, v.escrowId));
    }

    /// @dev C03, D66.
    function test_RevertGiven_VoucherRevoked() external givenSystemNotPaused whenCallerIsBuyer whenVoucherNotExpired {
        Voucher memory v = _voucher();
        vm.prank(termsApprover);
        escrowFactory.revokeVoucher(v.escrowId);
        _expectCreateRevert(v, abi.encodeWithSelector(IEscrowFactory.VoucherIsRevoked.selector, v.escrowId));
    }

    /// @dev C04, D95: zero addresses, buyer equal to seller, arbiter equal to a party.
    function test_RevertWhen_PartiesInvalid()
        external
        givenSystemNotPaused
        whenCallerIsBuyer
        whenVoucherNotExpired
        givenVoucherUnused
    {
        bytes memory invalidParties = abi.encodeWithSelector(IEscrowFactory.InvalidParties.selector);
        Voucher memory v = _voucher();

        v.seller = address(0);
        _expectCreateRevert(v, invalidParties);
        v = _voucher();
        v.arbiter = address(0);
        _expectCreateRevert(v, invalidParties);
        v = _voucher();
        v.seller = buyer;
        _expectCreateRevert(v, invalidParties);
        v = _voucher();
        v.arbiter = buyer;
        _expectCreateRevert(v, invalidParties);
        v = _voucher();
        v.arbiter = seller;
        _expectCreateRevert(v, invalidParties);
    }

    /// @dev C05, D90: zero, or not a multiple of CENT.
    function test_RevertWhen_PaymentAmountInvalid()
        external
        givenSystemNotPaused
        whenCallerIsBuyer
        whenVoucherNotExpired
        givenVoucherUnused
    {
        uint256[3] memory amounts = [uint256(0), Constants.CENT - 1, _brl(5000) + 1];
        for (uint256 i; i < amounts.length; ++i) {
            Voucher memory v = _voucher();
            v.paymentAmount = amounts[i];
            _expectCreateRevert(v, abi.encodeWithSelector(IEscrowFactory.InvalidAmount.selector, amounts[i]));
        }
    }

    /// @dev C06, D95.
    function test_RevertWhen_DeadlineNotAfterVoucherDeadline()
        external
        givenSystemNotPaused
        whenCallerIsBuyer
        whenVoucherNotExpired
        givenVoucherUnused
    {
        Voucher memory v = _voucher();
        v.deadline = v.voucherDeadline;
        _expectCreateRevert(v, abi.encodeWithSelector(IEscrowFactory.InvalidDeadline.selector, v.deadline));
    }

    /// @dev C16, D122, PROP-33: the group is signed in the voucher and must be the active one.
    function test_RevertWhen_GroupNotActive()
        external
        givenSystemNotPaused
        whenCallerIsBuyer
        whenVoucherNotExpired
        givenVoucherUnused
    {
        Voucher memory v = _voucher();
        v.groupId = 2;
        _expectCreateRevert(v, abi.encodeWithSelector(IEscrowFactory.GroupNotActive.selector, 2, 1));
    }

    /// @dev C08, D47, D63: asset not allowlisted, or allowlisted under another standard.
    function test_RevertWhen_OnChainDeliveryAssetNotAllowed()
        external
        givenSystemNotPaused
        whenCallerIsBuyer
        whenVoucherNotExpired
        givenVoucherUnused
    {
        Voucher memory v = _voucher();
        v.deliveryKind = CounterpartKind.OnChain;
        v.deliveryStandard = AssetStandard.ERC20;
        v.deliveryAsset = address(brl);
        v.deliveryAmountOrId = 1e18;
        _expectCreateRevert(v, abi.encodeWithSelector(IEscrowFactory.DeliveryAssetNotAllowed.selector, address(brl)));

        v.deliveryAsset = address(deliveryNft); // allowlisted as ERC721, declared as ERC20
        _expectCreateRevert(
            v, abi.encodeWithSelector(IEscrowFactory.DeliveryAssetNotAllowed.selector, address(deliveryNft))
        );
    }

    /// @dev C09.
    function test_RevertWhen_OnChainErc20DeliveryAmountZero()
        external
        givenSystemNotPaused
        whenCallerIsBuyer
        whenVoucherNotExpired
        givenVoucherUnused
    {
        Voucher memory v = _voucher();
        v.deliveryKind = CounterpartKind.OnChain;
        v.deliveryStandard = AssetStandard.ERC20;
        v.deliveryAsset = address(deliveryToken);
        v.deliveryAmountOrId = 0;
        _expectCreateRevert(v, abi.encodeWithSelector(IEscrowFactory.InvalidAmount.selector, 0));
    }

    /// @dev C10: an off-chain delivery has no asset and no standard.
    function test_RevertWhen_OffChainDeliveryHasAnAsset()
        external
        givenSystemNotPaused
        whenCallerIsBuyer
        whenVoucherNotExpired
        givenVoucherUnused
    {
        Voucher memory v = _voucher();
        v.deliveryAsset = address(deliveryToken);
        _expectCreateRevert(
            v, abi.encodeWithSelector(IEscrowFactory.DeliveryAssetNotAllowed.selector, address(deliveryToken))
        );

        v = _voucher();
        v.deliveryStandard = AssetStandard.ERC20;
        _expectCreateRevert(v, abi.encodeWithSelector(IEscrowFactory.DeliveryAssetNotAllowed.selector, address(0)));
    }

    /// @dev C10, D90: the declared value of an off-chain delivery is in BRL, a positive multiple of CENT.
    function test_RevertWhen_OffChainDeliveryAmountInvalid()
        external
        givenSystemNotPaused
        whenCallerIsBuyer
        whenVoucherNotExpired
        givenVoucherUnused
    {
        Voucher memory v = _voucher();
        v.deliveryAmountOrId = 0;
        _expectCreateRevert(v, abi.encodeWithSelector(IEscrowFactory.InvalidAmount.selector, 0));
        v.deliveryAmountOrId = Constants.CENT + 1;
        _expectCreateRevert(v, abi.encodeWithSelector(IEscrowFactory.InvalidAmount.selector, Constants.CENT + 1));
    }

    /// @dev C11, D24, D62: a stranger's key, a TERMS_APPROVER with an execution delay, a malformed signature, and a
    /// field changed after signing.
    function test_RevertWhen_ApproverSignatureInvalid()
        external
        givenSystemNotPaused
        whenCallerIsBuyer
        whenVoucherNotExpired
        givenVoucherUnused
        whenContentValid
    {
        Voucher memory v = _voucher();
        bytes memory sellerSig = _sellerSig(v);
        bytes4 invalid = IEscrowFactory.InvalidApproverSignature.selector;

        (, uint256 strangerKey) = makeAddrAndKey("stranger");
        _expectInvalid(v, _sign(strangerKey, escrowFactory.hashVoucher(v)), sellerSig, invalid);

        (address delayed, uint256 delayedKey) = makeAddrAndKey("delayedApprover");
        vm.prank(timelock);
        accessManager.grantRole(Roles.TERMS_APPROVER, delayed, 1 hours);
        _expectInvalid(v, _sign(delayedKey, escrowFactory.hashVoucher(v)), sellerSig, invalid);

        _expectInvalid(v, new bytes(64), sellerSig, invalid);

        bytes memory approverSig = _approverSig(v);
        v.paymentAmount += Constants.CENT;
        _expectInvalid(v, approverSig, sellerSig, invalid);
    }

    /// @dev C12, D74: the seller never accepted, or accepted other terms.
    function test_RevertWhen_SellerSignatureInvalid()
        external
        givenSystemNotPaused
        whenCallerIsBuyer
        whenVoucherNotExpired
        givenVoucherUnused
        whenContentValid
    {
        Voucher memory v = _voucher();
        bytes memory approverSig = _approverSig(v);
        bytes4 invalid = IEscrowFactory.InvalidSellerSignature.selector;

        (, uint256 buyerKey) = makeAddrAndKey("buyer");
        _expectInvalid(
            v, approverSig, _sign(buyerKey, escrowFactory.hashSellerAcceptance(v.escrowId, v.termsCommitment)), invalid
        );
        _expectInvalid(
            v,
            approverSig,
            _sign(sellerKey, escrowFactory.hashSellerAcceptance(v.escrowId, keccak256("other"))),
            invalid
        );
    }

    /// @dev C13, D56: the arbiter lacks ARBITER, or holds it with an execution delay.
    function test_RevertWhen_ArbiterNotAuthorized()
        external
        givenSystemNotPaused
        whenCallerIsBuyer
        whenVoucherNotExpired
        givenVoucherUnused
        whenContentValid
        whenSignaturesValid
    {
        Voucher memory v = _voucher();
        address otherArbiter = makeAddr("otherArbiter");
        v.arbiter = otherArbiter;
        _expectCreateRevert(v, abi.encodeWithSelector(IEscrowFactory.ArbiterNotAuthorized.selector, otherArbiter));

        vm.prank(timelock);
        accessManager.grantRole(Roles.ARBITER, otherArbiter, 1 hours);
        _expectCreateRevert(v, abi.encodeWithSelector(IEscrowFactory.ArbiterNotAuthorized.selector, otherArbiter));
    }

    /// @dev C14, D72: buyer or seller without a valid KYC.
    function test_RevertWhen_APartyNotVerified()
        external
        givenSystemNotPaused
        whenCallerIsBuyer
        whenVoucherNotExpired
        givenVoucherUnused
        whenContentValid
        whenSignaturesValid
        whenArbiterAuthorized
    {
        Voucher memory v = _voucher();
        // Buyer alone without KYC: nothing downstream (the receivable goes to the seller) would catch it.
        vm.prank(platformSigner);
        registry.revokeKyc(buyer);
        _expectCreateRevert(v, abi.encodeWithSelector(IEscrowFactory.PartyNotVerified.selector, buyer));

        // Seller alone without KYC.
        _setKyc(buyer);
        vm.prank(platformSigner);
        registry.revokeKyc(seller);
        _expectCreateRevert(v, abi.encodeWithSelector(IEscrowFactory.PartyNotVerified.selector, seller));
    }

    function test_WhenDeliveryOffChain()
        external
        givenSystemNotPaused
        whenCallerIsBuyer
        whenVoucherNotExpired
        givenVoucherUnused
        whenContentValid
        whenSignaturesValid
        whenArbiterAuthorized
        whenPartiesVerified
    {
        Voucher memory v = _voucher();
        address predicted = escrowFactory.predictEscrowAddress(v.escrowId, 1);

        // it should emit {EscrowCreated}.
        vm.expectEmit(address(escrowFactory));
        emit IEscrowFactory.EscrowCreated(
            v.escrowId,
            predicted,
            buyer,
            seller,
            arbiter,
            v.termsCommitment,
            Constants.DEFAULT_FEE_BPS,
            v.deadline,
            1,
            Constants.DEFAULT_SETTLEMENT_HOLD
        );

        address escrow = _create(v);

        // it should create the escrow at the predicted address.
        assertEq(escrow, predicted);
        // it should register the escrow in the active group.
        assertTrue(escrowFactory.isEscrow(escrow));
        assertEq(escrowFactory.groupOf(escrow), 1);
        // it should mark the voucher as used.
        assertEq(uint8(escrowFactory.voucherStatus(v.escrowId)), uint8(VoucherStatus.Used));
        // it should initialize the escrow with the fee and hold snapshots.
        MockEscrowImplementation deal = MockEscrowImplementation(escrow);
        assertEq(deal.escrowId(), v.escrowId);
        assertEq(deal.feeBps(), Constants.DEFAULT_FEE_BPS);
        assertEq(deal.settlementHold(), Constants.DEFAULT_SETTLEMENT_HOLD);
        assertEq(deal.paymentAmount(), v.paymentAmount);
        // it should mint the receivable to the seller.
        assertEq(nft.ownerOf(uint256(v.escrowId)), seller);
        assertEq(nft.escrowOf(uint256(v.escrowId)), escrow);
    }

    function test_WhenDeliveryErc20()
        external
        givenSystemNotPaused
        whenCallerIsBuyer
        whenVoucherNotExpired
        givenVoucherUnused
        whenContentValid
        whenSignaturesValid
        whenArbiterAuthorized
        whenPartiesVerified
    {
        Voucher memory v = _voucher();
        v.deliveryKind = CounterpartKind.OnChain;
        v.deliveryStandard = AssetStandard.ERC20;
        v.deliveryAsset = address(deliveryToken);
        v.deliveryAmountOrId = 1e18 + 1; // any positive amount: the ERC-20 is not BRL
        // it should create the escrow.
        assertTrue(escrowFactory.isEscrow(_create(v)));
    }

    function test_WhenDeliveryErc721()
        external
        givenSystemNotPaused
        whenCallerIsBuyer
        whenVoucherNotExpired
        givenVoucherUnused
        whenContentValid
        whenSignaturesValid
        whenArbiterAuthorized
        whenPartiesVerified
    {
        Voucher memory v = _voucher();
        v.deliveryKind = CounterpartKind.OnChain;
        v.deliveryStandard = AssetStandard.ERC721;
        v.deliveryAsset = address(deliveryNft);
        v.deliveryAmountOrId = 0; // token id 0 is a valid ERC-721 id
        // it should create the escrow.
        assertTrue(escrowFactory.isEscrow(_create(v)));
    }

    /// @dev D74, D90: the seller's smart account validates its own acceptance through ERC-1271.
    function test_WhenSellerIsASmartAccount()
        external
        givenSystemNotPaused
        whenCallerIsBuyer
        whenVoucherNotExpired
        givenVoucherUnused
        whenContentValid
        whenSignaturesValid
        whenArbiterAuthorized
        whenPartiesVerified
    {
        MockERC1271Wallet sellerAccount = new MockERC1271Wallet(seller);
        _setKyc(address(sellerAccount));
        Voucher memory v = _voucher();
        v.seller = address(sellerAccount);

        // it should accept the ERC-1271 acceptance.
        address escrow = _create(v);
        assertEq(nft.ownerOf(uint256(v.escrowId)), address(sellerAccount));
        assertTrue(escrowFactory.isEscrow(escrow));
    }

    function _expectInvalid(Voucher memory v, bytes memory approverSig, bytes memory sellerSig, bytes4 selector)
        private
    {
        vm.expectRevert(selector);
        vm.prank(v.buyer);
        escrowFactory.createEscrow(v, approverSig, sellerSig);
    }
}
