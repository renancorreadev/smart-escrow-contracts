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
import {AssetStandard, Counterpart, CounterpartKind, State, Voucher} from "./types/EscrowTypes.sol";

/// @title Deal
/// @notice One deal between a buyer and a seller (D20, D25). The payment is always BRL minted into the escrow after the
/// bank reconciles the buyer's Pix (D78, D82); the delivery is an allowlisted ERC-20 or ERC-721 deposited by the seller,
/// or an off-chain delivery attested by the platform (D40, D63). When both are fulfilled and the settlement hold is
/// over, `settle` delivers the asset to the buyer, burns the BRL and records what the bank pays to the receivable
/// holder (D77, D133).
/// @dev Implementation behind the group's UpgradeableBeacon; one BeaconProxy per deal, created and initialized by the
/// factory in one transaction. Roles are read straight from the AccessManager with `hasRole` and must have zero
/// execution delay (D62): the escrow functions are not registered as AccessManager targets. The global pause is read
/// from the factory (D68). Storage lives in an ERC-7201 namespace whose struct already holds the dispute fields used by
/// part 2 (#9), so the layout does not change between the two deliveries.
/// @custom:security The contract trusts: the factory (registry, pause, fee and hold snapshot), the AccessManager (roles),
/// the BrlToken and ReceivableNFT (own contracts, upgraded only by the Timelock), and the platform signer for what it
/// cannot see (the Pix, the off-chain delivery). Delivery tokens are untrusted: every state change is written before
/// they are called, every mutating function is nonReentrant, and received balances are checked (D47, D100).
contract Escrow is Initializable, ReentrancyGuard {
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
        // Dispute fields, written by part 2 (#9).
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
        uint64 releaseAt = $.paymentFundedAt + $.settlementHold;
        // The hold lasts days; validator timestamp drift (seconds, permissioned QBFT) does not matter.
        // slither-disable-next-line timestamp
        if (_now() < releaseAt) revert IEscrow.SettlementHoldActive(releaseAt); // forge-lint: disable-line(block-timestamp)

        uint256 tokenId = uint256($.escrowId);
        address holder = IERC721(address(RECEIVABLE_NFT)).ownerOf(tokenId);
        if (msg.sender != $.buyer && msg.sender != $.seller && msg.sender != holder) _requireRole(Roles.SETTLER);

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

    /// @notice Releases the held payment once the receivable holder has KYC (D44, D73).
    /// @dev Any caller: the rule is in the contract. The holder is read now (`ownerOf`): in PaymentHeld the receivable
    /// can still be assigned to an account with KYC, which then receives. Burns the held BRL and the receivable.
    function releaseHeldPayment() external nonReentrant whenNotPaused {
        EscrowStorage storage $ = _getStorage();
        if ($.state != State.PaymentHeld) revert IEscrow.InvalidState($.state);
        address holder = IERC721(address(RECEIVABLE_NFT)).ownerOf(uint256($.escrowId));
        if (!IDENTITY_REGISTRY.isVerified(holder)) revert IEscrow.HolderNotVerified(holder);

        uint256 net = $.heldNetAmount;
        $.heldNetAmount = 0;
        $.state = State.Settled;
        BRL_TOKEN.burn(net);
        RECEIVABLE_NFT.burn();
        // forge-lint: disable-next-line(reentrancy-events)
        emit IEscrow.HeldPaymentReleased($.escrowId, holder, net);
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
        if ($.disputeOpenedAt == 0) return 0;
        uint64 pausedSinceOpen = IEscrowFactory(FACTORY).totalPausedDuration() - $.pauseAtDisputeOpen;
        return $.disputeOpenedAt + Constants.ARBITRATION_PERIOD + pausedSinceOpen;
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
