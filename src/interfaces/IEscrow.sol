// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Counterpart, Outcome, RefundReason, State, Voucher} from "../types/EscrowTypes.sol";

/// @title Deal
/// @notice A deal between a buyer and a seller: holds the on-chain counterparts, receives the BRL minting, settles as
/// delivery versus payment by burning the BRL, and handles disputes, reversals and refunds (D20, D25, D51, D77, D133,
/// D135).
/// @dev Implementation behind the group's beacon; one BeaconProxy instance per deal. Events are emitted from the
/// proxy address, which the indexer checks against the CREATE2 address.
interface IEscrow {
    /// @notice BRL minted into the escrow after the Pix payment was reconciled (D81).
    event PaymentFunded(bytes32 indexed escrowId, uint256 amount, bytes32 pixRefCommitment);
    /// @notice On-chain delivery deposited by the seller.
    event DeliveryDeposited(bytes32 indexed escrowId, address asset, uint256 amountOrId);
    /// @notice Off-chain delivery attested (D40, D50).
    event CounterpartAttested(bytes32 indexed escrowId, bytes32 evidenceCommitment, uint256 declaredAmount);
    /// @notice Both counterparts are fulfilled.
    event EscrowReady(bytes32 indexed escrowId);
    /// @notice Settled: the bank pays `netAmount` via Pix to the holder (D77).
    event Settled(bytes32 indexed escrowId, address indexed holder, uint256 netAmount, uint256 fee);
    /// @notice Settled with the payment held: the holder has no KYC (D44, D98).
    event PaymentHeld(bytes32 indexed escrowId, address indexed holder, uint256 netAmount, uint256 fee);
    /// @notice Held payment released to the holder (D73).
    event HeldPaymentReleased(bytes32 indexed escrowId, address indexed holder, uint256 netAmount);
    /// @notice Dispute opened by one of the parties.
    event DisputeOpened(bytes32 indexed escrowId, address indexed openedBy, bytes32 reasonCommitment);
    /// @notice Dispute decided by the arbiter.
    event DisputeResolved(bytes32 indexed escrowId, address indexed arbiter, Outcome outcome);
    /// @notice Arbiter replaced by the Timelock (D71).
    event ArbiterReassigned(bytes32 indexed escrowId, address oldArbiter, address newArbiter);
    /// @notice Refunded: the bank returns the Pix payment to the buyer (D51, D54, D135).
    event Refunded(bytes32 indexed escrowId, address indexed buyer, uint256 paymentAmount, RefundReason reason);
    /// @notice Delivery returned to the seller (D99, D105).
    event DeliveryReturnWithdrawn(bytes32 indexed escrowId, address indexed seller, address asset, uint256 amountOrId);
    /// @notice Payment reversed after a Pix fraud claim (MED), emitted before Refunded (D135). The SOC alerts on every
    /// occurrence (T53).
    event PaymentReversed(bytes32 indexed escrowId, bytes32 reversalCommitment);

    /// @notice `initialize` called by someone other than the factory.
    error NotFactory(address caller);
    /// @notice The current state does not allow the function.
    error InvalidState(State current);
    /// @notice The caller lacks the role or is not one of the allowed parties.
    error Unauthorized(address caller);
    /// @notice The role has a non-zero execution delay (D62).
    error RoleHasExecutionDelay(uint64 roleId);
    /// @notice Action at or after the deadline.
    error DeadlinePassed(uint64 deadline);
    /// @notice Refund in Active before the deadline.
    error DeadlineNotReached(uint64 deadline);
    /// @notice The counterpart is already fulfilled.
    error AlreadyFulfilled();
    /// @notice Deposit of an off-chain delivery or attestation of an on-chain delivery.
    error WrongCounterpartKind();
    /// @notice The amount declared in the attestation differs from the delivery amount (D50).
    error AmountMismatch(uint256 declared, uint256 expected);
    /// @notice The amount received differs from the expected one (fee-on-transfer token).
    error BalanceMismatch(uint256 received, uint256 expected);
    /// @notice The holder has no KYC when releasing the held payment.
    error HolderNotVerified(address holder);
    /// @notice Decision after the arbitration period (D54).
    error ArbitrationPeriodOver(uint64 endsAt);
    /// @notice Refund of a dispute before the arbitration period ends.
    error ArbitrationPeriodActive(uint64 endsAt);
    /// @notice The caller is not the deal's arbiter.
    error NotArbiter(address caller);
    /// @notice The arbiter lost the ARBITER role (D67).
    error ArbiterRevoked(address arbiter);
    /// @notice The replacement lacks ARBITER, is zero or is a party.
    error InvalidArbiter(address newArbiter);
    /// @notice The commitment is zero.
    error EmptyCommitment();
    /// @notice After transferFrom, the escrow does not own the ERC-721.
    error DeliveryNotReceived(address asset, uint256 tokenId);
    /// @notice Delivery decision or reversal without the BRL minted (D92, D135).
    error PaymentNotFunded();
    /// @notice Settlement before the end of the settlement hold (D133, PROP-31).
    error SettlementHoldActive(uint64 releaseAt);
    /// @notice Delivery decision while the on-chain delivery has not been deposited.
    error DeliveryNotDeposited();
    /// @notice No pending return.
    error NothingToWithdraw();
    /// @notice The system is paused (D91). Same selector as OpenZeppelin's Pausable error.
    error EnforcedPause();
    /// @notice Zero address given to the constructor.
    error InvalidAccount(address account);

    /// @notice Initializes the deal from the voucher, with the fee and the settlement hold captured at creation
    /// (D64, D133).
    /// @dev Factory only, in the same transaction as the CREATE2 deployment.
    /// @param v Voucher validated by the factory.
    /// @param feeBpsSnapshot Fee in force at the factory.
    /// @param settlementHoldSnapshot Settlement hold in force at the factory.
    function initialize(Voucher calldata v, uint16 feeBpsSnapshot, uint32 settlementHoldSnapshot) external;

    /// @notice Mints the payment BRL into the escrow after the Pix payment was reconciled (D78, D81).
    /// @dev BRL_MINTER role with zero delay; Active state; blocked by the pause.
    /// @param pixRefCommitment HMAC commitment to the Pix reference.
    function fundPayment(bytes32 pixRefCommitment) external;

    /// @notice Deposits the on-chain delivery (PROP-16).
    /// @dev Seller only; Active state; blocked by the pause.
    function depositDelivery() external;

    /// @notice Attests the off-chain delivery (D40, D50).
    /// @dev ATTESTOR role with zero delay; Active state; blocked by the pause.
    /// @param evidenceCommitment HMAC commitment to the evidence.
    /// @param declaredAmount Declared amount, equal to the delivery amount.
    function attest(bytes32 evidenceCommitment, uint256 declaredAmount) external;

    /// @notice Settles delivery versus payment after the settlement hold: burns the BRL and delivers the asset to the
    /// buyer (D53, D133).
    /// @dev SETTLER, buyer, seller or receivable holder; Ready state; blocked by the pause.
    function settle() external;

    /// @notice Reverses the payment after a Pix fraud claim (MED) and refunds (D135).
    /// @dev PAYMENT_REVERSER role with zero delay; Active, Ready or Disputed with a funded payment; blocked by the
    /// pause.
    /// @param reversalCommitment HMAC commitment to the bank's reversal order.
    function reversePayment(bytes32 reversalCommitment) external;

    /// @notice Releases the held payment once the holder has KYC (D73).
    /// @dev Any account; PaymentHeld state; blocked by the pause.
    function releaseHeldPayment() external;

    /// @notice Opens a dispute (D14).
    /// @dev Buyer or seller; Active (before the deadline) or Ready; blocked by the pause.
    /// @param reasonCommitment HMAC commitment to the reason.
    function openDispute(bytes32 reasonCommitment) external;

    /// @notice Decides the dispute (D54, D67).
    /// @dev The deal's arbiter, holding ARBITER; Disputed state; within the arbitration period.
    /// @param outcome Delivery fulfilled or refund.
    function resolveDispute(Outcome outcome) external;

    /// @notice Replaces the arbiter without restarting the arbitration period (D71).
    /// @dev Timelock only; Disputed state; allowed while paused.
    /// @param newArbiter New arbiter, holding ARBITER and not a party.
    function reassignArbiter(address newArbiter) external;

    /// @notice Refunds after the deadline (Active) or after the arbitration period (Disputed) (D51, D54).
    /// @dev Any account; allowed while paused (D55).
    function refund() external;

    /// @notice Returns the on-chain delivery of a refunded deal to the seller (D99, D105).
    /// @dev Seller only; allowed while paused.
    function withdrawReturnedDelivery() external;

    /// @notice Factory that created the deal (immutable in the implementation; checked by createGroup, PROP-36).
    function FACTORY() external view returns (address factory);

    /// @notice Implementation version (PROP-37).
    function VERSION() external view returns (uint16 version);

    /// @notice Current state.
    function state() external view returns (State current);

    /// @notice Deal id.
    function escrowId() external view returns (bytes32 id);

    /// @notice Parties and arbiter.
    function parties() external view returns (address buyer, address seller, address arbiter);

    /// @notice HMAC commitment to the terms (D43).
    function termsCommitment() external view returns (bytes32 commitment);

    /// @notice Payment counterpart (BRL).
    function payment() external view returns (Counterpart memory counterpart);

    /// @notice Delivery counterpart.
    function delivery() external view returns (Counterpart memory counterpart);

    /// @notice Deadline to fulfill both counterparts.
    function deadline() external view returns (uint64 timestamp);

    /// @notice Fee captured at creation, in basis points (D64).
    function feeBps() external view returns (uint16 fee);

    /// @notice Settlement hold captured at creation, in seconds (D133).
    function settlementHold() external view returns (uint32 hold);

    /// @notice Time at which the BRL was minted (zero before that).
    function paymentFundedAt() external view returns (uint64 timestamp);

    /// @notice Time from which settle is allowed (zero if the BRL was not minted).
    function settlementReleaseAt() external view returns (uint64 timestamp);

    /// @notice Dispute data (zeros if there was none).
    function dispute() external view returns (uint64 openedAt, address openedBy, bytes32 reasonCommitment);

    /// @notice End of the arbitration period, excluding paused time (D94). Zero without a dispute.
    function arbitrationEndsAt() external view returns (uint64 timestamp);

    /// @notice Whether an on-chain delivery is waiting to be withdrawn by the seller (D99).
    function deliveryReturnPending() external view returns (bool pending);

    /// @notice Whether the receivable cannot be transferred now: dispute, 3-day window or settlement hold (D60,
    /// PROP-38).
    function isReceivableTransferLocked() external view returns (bool locked);
}
