// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {IAccessManager} from "@openzeppelin/contracts/access/manager/IAccessManager.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

import {IBrlToken} from "./interfaces/IBrlToken.sol";
import {IEscrow} from "./interfaces/IEscrow.sol";
import {IEscrowFactory} from "./interfaces/IEscrowFactory.sol";
import {IIdentityRegistry} from "./interfaces/IIdentityRegistry.sol";
import {IReceivableNFT} from "./interfaces/IReceivableNFT.sol";
import {Constants} from "./libraries/Constants.sol";
import {Roles} from "./libraries/Roles.sol";
import {
    AssetStandard,
    Counterpart,
    CounterpartKind,
    Outcome,
    RefundReason,
    State,
    Voucher
} from "./types/EscrowTypes.sol";

/// @title Deal
/// @notice One deal between a buyer and a seller (D20, D25). The payment is always BRL minted into the escrow after the
/// bank reconciles the buyer's Pix (D78, D82); the delivery is an allowlisted ERC-20 or ERC-721 deposited by the seller,
/// or an off-chain delivery attested by the platform (D40, D63). When both are fulfilled and the settlement hold is
/// over, `settle` delivers the asset to the buyer, burns the BRL and records what the bank pays to the receivable
/// holder (D77, D133).
/// @dev Implementation behind the group's UpgradeableBeacon; one BeaconProxy per deal, created and initialized by the
/// factory in one transaction. Roles are read straight from the AccessManager with `hasRole` and must have zero
/// execution delay (D62): the escrow functions are not registered as AccessManager targets. The global pause is read
/// from the factory (D68); `refund` and `withdrawReturnedDelivery` ignore it, so money never gets stuck (D55, D99).
/// Disputes go to the arbiter, whose period excludes paused time (D54, D94); a Pix fraud claim (MED) reverses an
/// unsettled deal (D135). Storage lives in an ERC-7201 namespace whose field order is the beacon layout.
/// @custom:security The contract trusts: the factory (registry, pause, fee and hold snapshot), the AccessManager (roles),
/// the BrlToken and ReceivableNFT (own contracts, upgraded only by the Timelock), and the platform signer for what it
/// cannot see (the Pix, the off-chain delivery, the MED order). Delivery tokens are untrusted: every state change is
/// written before they are called, value-moving functions are nonReentrant, received balances are checked (D47, D100),
/// and a refund never pushes the delivery back: the seller pulls it (D99), so a hostile token cannot block a refund.
contract Escrow is Initializable, ReentrancyGuard, IEscrow {
    using SafeERC20 for IERC20;

    /// @custom:storage-location erc7201:smartescrow.storage.Escrow
    struct EscrowStorage {
        bytes32 escrowId;
        address buyer;
        address seller;
        address arbiter;
        bytes32 termsCommitment;
        Counterpart payment;
        Counterpart delivery;
        uint64 deadline;
        uint16 feeBps;
        uint32 settlementHold;
        uint64 paymentFundedAt;
        State state;
        uint256 heldNetAmount;
        uint64 disputeOpenedAt;
        uint64 pauseAtDisputeOpen;
        address disputeOpenedBy;
        bytes32 disputeReasonCommitment;
        bool deliveryReturnPending;
    }

    // keccak256(abi.encode(uint256(keccak256("smartescrow.storage.Escrow")) - 1)) & ~bytes32(uint256(0xff))
    bytes32 private constant STORAGE_LOCATION = 0x33a7b08e27c924fefb6cd4c55bee4d4ed0042ba4d09b0b8991a44ee2960dde00;

    /// @notice Implementation version (PROP-37). Bumped by every new implementation.
    uint16 public constant VERSION = 1;

    /// @notice Factory that creates and initializes the deals. Immutable in the implementation (PROP-22): checked by
    /// `createGroup` (PROP-36).
    address public immutable FACTORY;
    /// @notice AccessManager read with `hasRole` (D62).
    IAccessManager public immutable ACCESS_MANAGER;
    /// @notice BRL receipt token minted into and burned from this escrow (D82).
    IBrlToken public immutable BRL_TOKEN;
    /// @notice Seller receivable, minted at initialization (D7).
    IReceivableNFT public immutable RECEIVABLE_NFT;
    /// @notice KYC registry, read for the holder at settlement (D44).
    IIdentityRegistry public immutable IDENTITY_REGISTRY;
    /// @notice Timelock: the only caller of reassignArbiter (part 2, D71).
    address public immutable TIMELOCK;

    /// @dev Global pause, read from the factory (D68, D91).
    modifier whenNotPaused() {
        _requireNotPaused();
        _;
    }

    /// @param factory EscrowFactory proxy (predicted at deployment step n12).
    /// @param accessManager AccessManager.
    /// @param brlToken BrlToken proxy.
    /// @param receivableNft ReceivableNFT proxy.
    /// @param identityRegistry IdentityRegistry proxy.
    /// @param timelock TimelockController.
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor(
        address factory,
        address accessManager,
        address brlToken,
        address receivableNft,
        address identityRegistry,
        address timelock
    ) {
        if (factory == address(0)) revert IEscrow.InvalidAccount(factory);
        if (accessManager == address(0)) revert IEscrow.InvalidAccount(accessManager);
        if (brlToken == address(0)) revert IEscrow.InvalidAccount(brlToken);
        if (receivableNft == address(0)) revert IEscrow.InvalidAccount(receivableNft);
        if (identityRegistry == address(0)) revert IEscrow.InvalidAccount(identityRegistry);
        if (timelock == address(0)) revert IEscrow.InvalidAccount(timelock);
        FACTORY = factory;
        ACCESS_MANAGER = IAccessManager(accessManager);
        BRL_TOKEN = IBrlToken(brlToken);
        RECEIVABLE_NFT = IReceivableNFT(receivableNft);
        IDENTITY_REGISTRY = IIdentityRegistry(identityRegistry);
        TIMELOCK = timelock;
        _disableInitializers();
    }

    /* ---------------------------------------------------------------- initialization */

    /// @notice Initializes the deal from the voucher, with the fee and the settlement hold captured at creation
    /// (D64, D133).
    /// @dev Factory only, in the same transaction as the CREATE2 deployment. The factory already validated the voucher.
    /// All state is written before the only external call, the receivable mint, which has no receiver callback.
    /// @param v Voucher validated by the factory.
    /// @param feeBpsSnapshot Fee in force at the factory.
    /// @param settlementHoldSnapshot Settlement hold in force at the factory.
    function initialize(Voucher calldata v, uint16 feeBpsSnapshot, uint32 settlementHoldSnapshot) external initializer {
        if (msg.sender != FACTORY) revert IEscrow.NotFactory(msg.sender);
        EscrowStorage storage $ = _getStorage();
        $.escrowId = v.escrowId;
        $.buyer = v.buyer;
        $.seller = v.seller;
        $.arbiter = v.arbiter;
        $.termsCommitment = v.termsCommitment;
        $.payment = Counterpart({
            kind: CounterpartKind.OnChain,
            standard: AssetStandard.ERC20,
            asset: address(BRL_TOKEN),
            amountOrId: v.paymentAmount,
            fulfilled: false,
            evidenceCommitment: bytes32(0)
        });
        $.delivery = Counterpart({
            kind: v.deliveryKind,
            standard: v.deliveryStandard,
            asset: v.deliveryAsset,
            amountOrId: v.deliveryAmountOrId,
            fulfilled: false,
            evidenceCommitment: bytes32(0)
        });
        $.deadline = v.deadline;
        $.feeBps = feeBpsSnapshot;
        $.settlementHold = settlementHoldSnapshot;
        $.state = State.Active;

        // The receivable id is the escrow id (D72); checked so a mismatch between the two contracts cannot go unseen.
        uint256 tokenId = RECEIVABLE_NFT.mint(v.seller);
        assert(tokenId == uint256(v.escrowId));
    }

    /* ---------------------------------------------------------------- value flows */

    /// @notice Mints the payment BRL into the escrow after the Pix payment was reconciled (D78, D81).
    /// @dev BRL_MINTER with zero delay; Active and before the deadline; once. The contract cannot see the Pix: the
    /// signer checks the bank's reconciliation proof before signing (D86, D114). The minted balance is checked (D100).
    /// @param pixRefCommitment HMAC commitment to the Pix reference (D43).
    function fundPayment(bytes32 pixRefCommitment) external nonReentrant whenNotPaused {
        _requireRole(Roles.BRL_MINTER);
        EscrowStorage storage $ = _getStorage();
        _requireActiveBeforeDeadline($);
        if ($.payment.fulfilled) revert IEscrow.AlreadyFulfilled();
        if (pixRefCommitment == bytes32(0)) revert IEscrow.EmptyCommitment();

        uint256 amount = $.payment.amountOrId;
        $.payment.fulfilled = true;
        $.paymentFundedAt = _now();

        // Reading the balance before and after the mint is the D100 check itself. The BRL is our own contract and this
        // function is nonReentrant, so the "stale balance" Slither reports cannot happen.
        // slither-disable-start reentrancy-balance
        uint256 balanceBefore = BRL_TOKEN.balanceOf(address(this));
        BRL_TOKEN.mint(amount);
        uint256 received = BRL_TOKEN.balanceOf(address(this)) - balanceBefore;
        if (received != amount) revert IEscrow.BalanceMismatch(received, amount);
        // slither-disable-end reentrancy-balance

        // forge-lint: disable-next-line(reentrancy-events)
        emit IEscrow.PaymentFunded($.escrowId, amount, pixRefCommitment);
        _markReadyIfComplete($);
    }

    /// @notice Deposits the on-chain delivery (PROP-16).
    /// @dev Seller only; Active and before the deadline; once. ERC-20 by safeTransferFrom with a received-balance check
    /// (fee-on-transfer or rebasing tokens fail, D47); ERC-721 by transferFrom with an ownerOf check (no receiver
    /// callback, D92). The seller approves the escrow first, in the same UserOperation.
    function depositDelivery() external nonReentrant whenNotPaused {
        EscrowStorage storage $ = _getStorage();
        if (msg.sender != $.seller) revert IEscrow.Unauthorized(msg.sender);
        _requireActiveBeforeDeadline($);
        if ($.delivery.kind != CounterpartKind.OnChain) revert IEscrow.WrongCounterpartKind();
        if ($.delivery.fulfilled) revert IEscrow.AlreadyFulfilled();

        $.delivery.fulfilled = true;
        address asset = $.delivery.asset;
        uint256 amountOrId = $.delivery.amountOrId;

        if ($.delivery.standard == AssetStandard.ERC20) {
            uint256 balanceBefore = IERC20(asset).balanceOf(address(this));
            IERC20(asset).safeTransferFrom(msg.sender, address(this), amountOrId);
            uint256 received = IERC20(asset).balanceOf(address(this)) - balanceBefore;
            if (received != amountOrId) revert IEscrow.BalanceMismatch(received, amountOrId);
        } else {
            IERC721(asset).transferFrom(msg.sender, address(this), amountOrId);
            if (IERC721(asset).ownerOf(amountOrId) != address(this)) {
                revert IEscrow.DeliveryNotReceived(asset, amountOrId);
            }
        }

        // forge-lint: disable-next-line(reentrancy-events)
        emit IEscrow.DeliveryDeposited($.escrowId, asset, amountOrId);
        _markReadyIfComplete($);
    }

    /// @notice Attests the off-chain delivery (D40, D50).
    /// @dev ATTESTOR with zero delay; Active and before the deadline; once. The declared amount must equal the delivery
    /// amount, so the signer applies its approval threshold to a value guaranteed on-chain (D50). No external call
    /// besides the role and pause reads, so no reentrancy guard.
    /// @param evidenceCommitment HMAC commitment to the evidence (D43).
    /// @param declaredAmount Declared amount, equal to the delivery amount.
    function attest(bytes32 evidenceCommitment, uint256 declaredAmount) external whenNotPaused {
        _requireRole(Roles.ATTESTOR);
        EscrowStorage storage $ = _getStorage();
        _requireActiveBeforeDeadline($);
        if ($.delivery.kind != CounterpartKind.OffChain) revert IEscrow.WrongCounterpartKind();
        if ($.delivery.fulfilled) revert IEscrow.AlreadyFulfilled();
        if (evidenceCommitment == bytes32(0)) revert IEscrow.EmptyCommitment();
        if (declaredAmount != $.delivery.amountOrId) {
            revert IEscrow.AmountMismatch(declaredAmount, $.delivery.amountOrId);
        }

        $.delivery.fulfilled = true;
        $.delivery.evidenceCommitment = evidenceCommitment;

        // forge-lint: disable-next-line(reentrancy-events)
        emit IEscrow.CounterpartAttested($.escrowId, evidenceCommitment, declaredAmount);
        _markReadyIfComplete($);
    }

    /// @notice Settles delivery versus payment after the settlement hold (D53, D77, D133).
    /// @dev Ready only, and only once `block.timestamp >= paymentFundedAt + settlementHold` (the hold does not discount
    /// paused time, PROP-32). Callers: buyer, seller, receivable holder, or SETTLER with zero delay. If the holder has
    /// KYC, the deal is Settled: all BRL and the receivable are burned. Otherwise it is PaymentHeld: only the fee is
    /// burned and the net stays until releaseHeldPayment (D44). In both paths the on-chain delivery goes to the buyer.
    /// The fee is rounded down to the cent; the remainder stays with the holder (D90).
    function settle() external nonReentrant whenNotPaused {
        EscrowStorage storage $ = _getStorage();
        if ($.state != State.Ready) revert IEscrow.InvalidState($.state);
        _requireHoldOver($);

        address holder = _holder($);
        if (msg.sender != $.buyer && msg.sender != $.seller && msg.sender != holder) _requireRole(Roles.SETTLER);
        _settle($, holder);
    }

    /// @notice Releases the held payment once the receivable holder has KYC (D44, D73).
    /// @dev Any caller: the rule is in the contract. The holder is read now (`ownerOf`): in PaymentHeld the receivable
    /// can still be assigned to an account with KYC, which then receives. Burns the held BRL and the receivable.
    function releaseHeldPayment() external nonReentrant whenNotPaused {
        EscrowStorage storage $ = _getStorage();
        if ($.state != State.PaymentHeld) revert IEscrow.InvalidState($.state);
        address holder = _holder($);
        if (!IDENTITY_REGISTRY.isVerified(holder)) revert IEscrow.HolderNotVerified(holder);

        uint256 net = $.heldNetAmount;
        $.heldNetAmount = 0;
        $.state = State.Settled;
        BRL_TOKEN.burn(net);
        RECEIVABLE_NFT.burn();
        // forge-lint: disable-next-line(reentrancy-events)
        emit IEscrow.HeldPaymentReleased($.escrowId, holder, net);
    }

    /* ---------------------------------------------------------------- dispute */

    /// @notice Opens a dispute (D14).
    /// @dev Buyer or seller only (not a receivable holder, D100); Active before the deadline (D92) or Ready at any time.
    /// Captures the paused time so far, which the arbitration period discounts (D94). The receivable locks through
    /// isReceivableTransferLocked (D60). Only view calls to trusted contracts, so no reentrancy guard.
    /// @param reasonCommitment HMAC commitment to the reason (D43, D98).
    function openDispute(bytes32 reasonCommitment) external whenNotPaused {
        EscrowStorage storage $ = _getStorage();
        if (msg.sender != $.buyer && msg.sender != $.seller) revert IEscrow.Unauthorized(msg.sender);
        State current = $.state;
        if (current != State.Active && current != State.Ready) revert IEscrow.InvalidState(current);
        // slither-disable-next-line timestamp
        if (current == State.Active && _now() >= $.deadline) revert IEscrow.DeadlinePassed($.deadline); // forge-lint: disable-line(block-timestamp)
        if (reasonCommitment == bytes32(0)) revert IEscrow.EmptyCommitment();

        $.disputeOpenedAt = _now();
        $.pauseAtDisputeOpen = IEscrowFactory(FACTORY).totalPausedDuration();
        $.disputeOpenedBy = msg.sender;
        $.disputeReasonCommitment = reasonCommitment;
        $.state = State.Disputed;
        // forge-lint: disable-next-line(reentrancy-events)
        emit IEscrow.DisputeOpened($.escrowId, msg.sender, reasonCommitment);
    }

    /// @notice Decides the dispute (D54, D67).
    /// @dev The deal's arbiter, still holding ARBITER with zero delay, before the arbitration period ends (paused time
    /// excluded, D94). Deciding for the delivery requires the BRL minted (D92), the settlement hold over (PROP-31) and,
    /// for an on-chain delivery, the asset deposited; an off-chain delivery still pending is fulfilled by the decision
    /// (D100). It then runs the same settlement as `settle`. Deciding a refund runs the same refund as `refund`.
    /// @param outcome DeliveryFulfilled or Refund.
    function resolveDispute(Outcome outcome) external nonReentrant whenNotPaused {
        EscrowStorage storage $ = _getStorage();
        if ($.state != State.Disputed) revert IEscrow.InvalidState($.state);
        address currentArbiter = $.arbiter;
        if (msg.sender != currentArbiter) revert IEscrow.NotArbiter(msg.sender);
        if (!_hasRoleNow(Roles.ARBITER, currentArbiter)) revert IEscrow.ArbiterRevoked(currentArbiter);
        uint64 endsAt = _arbitrationEndsAt($);
        // slither-disable-next-line timestamp
        if (_now() >= endsAt) revert IEscrow.ArbitrationPeriodOver(endsAt); // forge-lint: disable-line(block-timestamp)

        if (outcome == Outcome.DeliveryFulfilled) {
            if (!$.payment.fulfilled) revert IEscrow.PaymentNotFunded();
            _requireHoldOver($);
            if (!$.delivery.fulfilled) {
                if ($.delivery.kind == CounterpartKind.OnChain) revert IEscrow.DeliveryNotDeposited();
                $.delivery.fulfilled = true;
            }
            // forge-lint: disable-next-line(reentrancy-events)
            emit IEscrow.DisputeResolved($.escrowId, currentArbiter, outcome);
            _settle($, _holder($));
        } else {
            // forge-lint: disable-next-line(reentrancy-events)
            emit IEscrow.DisputeResolved($.escrowId, currentArbiter, outcome);
            _refund($, RefundReason.ArbiterDecision);
        }
    }

    /// @notice Replaces the arbiter without restarting the arbitration period (D71).
    /// @dev Timelock only (an operation public for 48 h, D97); Disputed; allowed while paused (D91). The replacement must
    /// hold ARBITER with zero delay and be neither a party nor the current arbiter (D95, D106).
    /// @param newArbiter Replacement arbiter.
    function reassignArbiter(address newArbiter) external {
        if (msg.sender != TIMELOCK) revert IEscrow.Unauthorized(msg.sender);
        EscrowStorage storage $ = _getStorage();
        if ($.state != State.Disputed) revert IEscrow.InvalidState($.state);
        address oldArbiter = $.arbiter;
        if (
            newArbiter == address(0) || newArbiter == $.buyer || newArbiter == $.seller || newArbiter == oldArbiter
                || !_hasRoleNow(Roles.ARBITER, newArbiter)
        ) revert IEscrow.InvalidArbiter(newArbiter);

        $.arbiter = newArbiter;
        // forge-lint: disable-next-line(reentrancy-events)
        emit IEscrow.ArbiterReassigned($.escrowId, oldArbiter, newArbiter);
    }

    /* ---------------------------------------------------------------- reversal and refund */

    /// @notice Reverses the payment after a Pix fraud claim (MED) and refunds (D135).
    /// @dev PAYMENT_REVERSER with zero delay; Active, Ready or Disputed with the BRL minted; never a settled deal
    /// (I-C18); blocked by the pause (PROP-34). The contract cannot see the MED: the signer requires the bank's signed
    /// reversal order bound to the funding Pix and two operator approvals before signing (D135, PROP-35).
    /// @param reversalCommitment HMAC commitment to the bank's reversal order (D43).
    function reversePayment(bytes32 reversalCommitment) external nonReentrant whenNotPaused {
        _requireRole(Roles.PAYMENT_REVERSER);
        EscrowStorage storage $ = _getStorage();
        State current = $.state;
        if (current != State.Active && current != State.Ready && current != State.Disputed) {
            revert IEscrow.InvalidState(current);
        }
        if (!$.payment.fulfilled) revert IEscrow.PaymentNotFunded();
        if (reversalCommitment == bytes32(0)) revert IEscrow.EmptyCommitment();

        // forge-lint: disable-next-line(reentrancy-events)
        emit IEscrow.PaymentReversed($.escrowId, reversalCommitment);
        _refund($, RefundReason.PaymentReversed);
    }

    /// @notice Refunds after the deadline (Active) or after the arbitration period (Disputed) (D51, D54).
    /// @dev Any caller, no keeper (D15); NOT blocked by the pause (D55, I-C13). Boundaries are exclusive against the
    /// actions: they need `now < deadline`, the refund needs `now >= deadline` (PROP-06).
    function refund() external nonReentrant {
        EscrowStorage storage $ = _getStorage();
        State current = $.state;
        RefundReason reason = RefundReason.DeadlinePassed;
        if (current == State.Active) {
            // slither-disable-next-line timestamp
            if (_now() < $.deadline) revert IEscrow.DeadlineNotReached($.deadline); // forge-lint: disable-line(block-timestamp)
        } else if (current == State.Disputed) {
            uint64 endsAt = _arbitrationEndsAt($);
            // slither-disable-next-line timestamp
            if (_now() < endsAt) revert IEscrow.ArbitrationPeriodActive(endsAt); // forge-lint: disable-line(block-timestamp)
            reason = RefundReason.ArbitrationExpired;
        } else {
            revert IEscrow.InvalidState(current);
        }
        _refund($, reason);
    }

    /// @notice Returns the on-chain delivery of a refunded deal to the seller (D99, D105).
    /// @dev Seller only; the destination is always the seller, so a token freeze cannot be bypassed (D105). Not
    /// blocked by the pause (D99). If the token reverts (paused, seller blocklisted), everything reverts and the return
    /// stays pending.
    function withdrawReturnedDelivery() external nonReentrant {
        EscrowStorage storage $ = _getStorage();
        if ($.state != State.Refunded) revert IEscrow.InvalidState($.state);
        if (msg.sender != $.seller) revert IEscrow.Unauthorized(msg.sender);
        if (!$.deliveryReturnPending) revert IEscrow.NothingToWithdraw();

        $.deliveryReturnPending = false;
        address asset = $.delivery.asset;
        uint256 amountOrId = $.delivery.amountOrId;
        if ($.delivery.standard == AssetStandard.ERC20) {
            IERC20(asset).safeTransfer(msg.sender, amountOrId);
        } else {
            IERC721(asset).transferFrom(address(this), msg.sender, amountOrId);
        }
        // forge-lint: disable-next-line(reentrancy-events)
        emit IEscrow.DeliveryReturnWithdrawn($.escrowId, msg.sender, asset, amountOrId);
    }

    /* ---------------------------------------------------------------- views */

    /// @notice Current state.
    function state() external view returns (State current) {
        return _getStorage().state;
    }

    /// @notice Deal id (CREATE2 salt and receivable token id, D72).
    function escrowId() external view returns (bytes32 id) {
        return _getStorage().escrowId;
    }

    /// @notice Parties and arbiter.
    function parties() external view returns (address buyer, address seller, address arbiter) {
        EscrowStorage storage $ = _getStorage();
        return ($.buyer, $.seller, $.arbiter);
    }

    /// @notice HMAC commitment to the terms (D43).
    function termsCommitment() external view returns (bytes32 commitment) {
        return _getStorage().termsCommitment;
    }

    /// @notice Payment counterpart (BRL).
    function payment() external view returns (Counterpart memory counterpart) {
        return _getStorage().payment;
    }

    /// @notice Delivery counterpart.
    function delivery() external view returns (Counterpart memory counterpart) {
        return _getStorage().delivery;
    }

    /// @notice Deadline to fulfill both counterparts.
    function deadline() external view returns (uint64 timestamp) {
        return _getStorage().deadline;
    }

    /// @notice Fee captured at creation, in basis points (D64).
    function feeBps() external view returns (uint16 fee) {
        return _getStorage().feeBps;
    }

    /// @notice Settlement hold captured at creation, in seconds (D133).
    function settlementHold() external view returns (uint32 hold) {
        return _getStorage().settlementHold;
    }

    /// @notice Time at which the BRL was minted (zero before that).
    function paymentFundedAt() external view returns (uint64 timestamp) {
        return _getStorage().paymentFundedAt;
    }

    /// @notice Time from which settle is allowed (zero if the BRL was not minted).
    function settlementReleaseAt() external view returns (uint64 timestamp) {
        EscrowStorage storage $ = _getStorage();
        return $.paymentFundedAt == 0 ? 0 : $.paymentFundedAt + $.settlementHold;
    }

    /// @notice Net amount held for the receivable holder while in PaymentHeld (D44).
    function heldNetAmount() external view returns (uint256 amount) {
        return _getStorage().heldNetAmount;
    }

    /// @notice Dispute data (zeros if there was none).
    function dispute() external view returns (uint64 openedAt, address openedBy, bytes32 reasonCommitment) {
        EscrowStorage storage $ = _getStorage();
        return ($.disputeOpenedAt, $.disputeOpenedBy, $.disputeReasonCommitment);
    }

    /// @notice End of the arbitration period, excluding paused time (D94). Zero without a dispute.
    function arbitrationEndsAt() external view returns (uint64 timestamp) {
        EscrowStorage storage $ = _getStorage();
        return $.disputeOpenedAt == 0 ? 0 : _arbitrationEndsAt($);
    }

    /// @notice Whether an on-chain delivery is waiting to be withdrawn by the seller (D99).
    function deliveryReturnPending() external view returns (bool pending) {
        return _getStorage().deliveryReturnPending;
    }

    /// @notice Whether the receivable cannot be transferred now (D60, PROP-38): during a dispute, in Active from
    /// `deadline - RECEIVABLE_LOCK_WINDOW`, and in Active or Ready while the settlement hold runs.
    /// @dev Read by the ReceivableNFT on every assignment.
    function isReceivableTransferLocked() external view returns (bool locked) {
        EscrowStorage storage $ = _getStorage();
        State current = $.state;
        if (current == State.Disputed) return true;
        uint64 now_ = _now();
        // Windows of days; validator drift does not matter. Written as an addition so a deadline shorter than the
        // window cannot underflow.
        // forge-lint: disable-start(block-timestamp)
        // slither-disable-next-line timestamp
        if (current == State.Active && now_ + Constants.RECEIVABLE_LOCK_WINDOW >= $.deadline) return true;
        // slither-disable-next-line timestamp
        return (current == State.Active || current == State.Ready) && $.paymentFundedAt != 0
            && now_ < $.paymentFundedAt + $.settlementHold;
        // forge-lint: disable-end(block-timestamp)
    }

    /* ---------------------------------------------------------------- internal */

    /// @dev Settlement shared by `settle` and `resolveDispute(DeliveryFulfilled)`. If the holder has KYC: Settled, all
    /// BRL and the receivable burned. Otherwise: PaymentHeld, only the fee burned, the net held (D44). In both paths the
    /// on-chain delivery goes to the buyer, last, because the delivery token is untrusted.
    function _settle(EscrowStorage storage $, address holder) private {
        uint256 amount = $.payment.amountOrId;
        uint256 fee = _fee(amount, $.feeBps);
        uint256 net = amount - fee;

        if (IDENTITY_REGISTRY.isVerified(holder)) {
            $.state = State.Settled;
            BRL_TOKEN.burn(amount);
            RECEIVABLE_NFT.burn();
            // forge-lint: disable-next-line(reentrancy-events)
            emit IEscrow.Settled($.escrowId, holder, net, fee);
        } else {
            $.state = State.PaymentHeld;
            $.heldNetAmount = net;
            BRL_TOKEN.burn(fee);
            // forge-lint: disable-next-line(reentrancy-events)
            emit IEscrow.PaymentHeld($.escrowId, holder, net, fee);
        }
        _deliverToBuyer($);
    }

    /// @dev Refund shared by `refund`, `resolveDispute(Refund)` and `reversePayment`. Terminal state first (CEI); burns
    /// the BRL if it was minted (the bank returns the Pix to its origin account, D135); marks an on-chain delivery for
    /// the seller to pull (D99), never pushing it; burns the receivable without payment (D60). Only our own contracts
    /// are called, so a hostile delivery token cannot block a refund.
    function _refund(EscrowStorage storage $, RefundReason reason) private {
        uint256 paidAmount = $.payment.fulfilled ? $.payment.amountOrId : 0;
        $.state = State.Refunded;
        if ($.delivery.kind == CounterpartKind.OnChain && $.delivery.fulfilled) $.deliveryReturnPending = true;

        if (paidAmount != 0) BRL_TOKEN.burn(paidAmount);
        RECEIVABLE_NFT.burn();
        // forge-lint: disable-next-line(reentrancy-events)
        emit IEscrow.Refunded($.escrowId, $.buyer, paidAmount, reason);
    }

    /// @dev Current receivable holder, read on demand (D26, D44).
    function _holder(EscrowStorage storage $) private view returns (address) {
        return IERC721(address(RECEIVABLE_NFT)).ownerOf(uint256($.escrowId));
    }

    /// @dev Settlement hold over: `now >= paymentFundedAt + settlementHold`, real time, no pause discount (D133,
    /// PROP-32). Used by `settle` and by `resolveDispute(DeliveryFulfilled)` (PROP-31).
    function _requireHoldOver(EscrowStorage storage $) private view {
        uint64 releaseAt = $.paymentFundedAt + $.settlementHold;
        // The hold lasts days; validator timestamp drift (seconds, permissioned QBFT) does not matter.
        // slither-disable-next-line timestamp
        if (_now() < releaseAt) revert IEscrow.SettlementHoldActive(releaseAt); // forge-lint: disable-line(block-timestamp)
    }

    /// @dev End of the arbitration period: 24 days from the opening plus the time paused since then (D54, D94).
    function _arbitrationEndsAt(EscrowStorage storage $) private view returns (uint64) {
        uint64 pausedSinceOpen = IEscrowFactory(FACTORY).totalPausedDuration() - $.pauseAtDisputeOpen;
        return $.disputeOpenedAt + Constants.ARBITRATION_PERIOD + pausedSinceOpen;
    }

    /// @dev Moves to Ready when both counterparts are fulfilled.
    function _markReadyIfComplete(EscrowStorage storage $) private {
        if ($.payment.fulfilled && $.delivery.fulfilled) {
            $.state = State.Ready;
            // Callers are nonReentrant (or, for attest, make only view calls), so the log order cannot be forged.
            // forge-lint: disable-next-line(reentrancy-events)
            emit IEscrow.EscrowReady($.escrowId);
        }
    }

    /// @dev Sends the on-chain delivery to the buyer; nothing for an off-chain delivery. Called last: the delivery token
    /// is untrusted, the state is already final and the caller is nonReentrant. ERC-721 by transferFrom (D92).
    function _deliverToBuyer(EscrowStorage storage $) private {
        if ($.delivery.kind != CounterpartKind.OnChain) return;
        if ($.delivery.standard == AssetStandard.ERC20) {
            IERC20($.delivery.asset).safeTransfer($.buyer, $.delivery.amountOrId);
        } else {
            IERC721($.delivery.asset).transferFrom(address(this), $.buyer, $.delivery.amountOrId);
        }
    }

    /// @dev Fee rounded down to the cent (D90): `(amount * feeBps / 10_000) / CENT * CENT`.
    function _fee(uint256 amount, uint16 bps) private pure returns (uint256) {
        // Dividing by CENT before multiplying back is the rounding itself, not a precision bug.
        // slither-disable-start divide-before-multiply
        // forge-lint: disable-next-line(divide-before-multiply)
        return (amount * bps / Constants.BPS_DENOMINATOR) / Constants.CENT * Constants.CENT;
        // slither-disable-end divide-before-multiply
    }

    function _requireActiveBeforeDeadline(EscrowStorage storage $) private view {
        if ($.state != State.Active) revert IEscrow.InvalidState($.state);
        // Deadlines are measured in days; validator timestamp drift does not matter.
        // slither-disable-next-line timestamp
        if (_now() >= $.deadline) revert IEscrow.DeadlinePassed($.deadline); // forge-lint: disable-line(block-timestamp)
    }

    /// @dev True if `account` holds `roleId` with zero execution delay (D62, D67).
    function _hasRoleNow(uint64 roleId, address account) private view returns (bool) {
        (bool isMember, uint32 executionDelay) = ACCESS_MANAGER.hasRole(roleId, account);
        return isMember && executionDelay == 0;
    }

    /// @dev `msg.sender` must hold `roleId` with zero execution delay (D62).
    function _requireRole(uint64 roleId) private view {
        (bool isMember, uint32 executionDelay) = ACCESS_MANAGER.hasRole(roleId, msg.sender);
        if (!isMember) revert IEscrow.Unauthorized(msg.sender);
        if (executionDelay != 0) revert IEscrow.RoleHasExecutionDelay(roleId);
    }

    function _requireNotPaused() private view {
        if (IEscrowFactory(FACTORY).paused()) revert IEscrow.EnforcedPause();
    }

    /// @dev Current time as uint64 (safe for the next ~584 billion years).
    function _now() private view returns (uint64) {
        // forge-lint: disable-next-line(unsafe-typecast)
        return uint64(block.timestamp); // forge-lint: disable-line(block-timestamp)
    }

    function _getStorage() private pure returns (EscrowStorage storage $) {
        assembly {
            $.slot := STORAGE_LOCATION
        }
    }
}
