// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

// Shared types of the Smart Escrow (LLD function catalog, smart-escrow:
// docs/architecture/solidity/catalogs/functions.md). The order of each enum's values is part of the ABI: the indexer
// and the backend decode the uint8. New values are only appended; never reorder (test/unit/base/Types.t.sol pins the
// order).

// Lifecycle of a deal (D51, D73, D135; uml/state/negociacao-on-chain.mmd).
enum State {
    Active,
    Ready,
    Disputed,
    PaymentHeld,
    Settled,
    Refunded
}

// Where a counterpart is fulfilled: on-chain (deposit or BRL minting) or off-chain (attestation, D40).
enum CounterpartKind {
    OnChain,
    OffChain
}

// Standard of the asset of an on-chain counterpart (D63). None marks an off-chain delivery or an asset outside the
// allowlist.
enum AssetStandard {
    None,
    ERC20,
    ERC721
}

// Arbiter decision (D54, D67).
enum Outcome {
    DeliveryFulfilled,
    Refund
}

// Reason for a refund, emitted in the Refunded event (D51, D54, D135).
enum RefundReason {
    DeadlinePassed,
    ArbiterDecision,
    ArbitrationExpired,
    PaymentReversed
}

// Status of a voucher in the factory (D24, D66).
enum VoucherStatus {
    Unused,
    Used,
    Revoked
}

// One counterpart of a deal (PROP-02): the Escrow stores two of them, payment and delivery.
struct Counterpart {
    CounterpartKind kind;
    // payment: always ERC20 (BrlToken); delivery: ERC20, ERC721 or None (off-chain)
    AssetStandard standard;
    // BrlToken for the payment; allowlisted asset for an on-chain delivery; zero for an off-chain delivery
    address asset;
    // amount (BRL with 6 decimals, a multiple of CENT, PROP-17) or ERC-721 token id
    uint256 amountOrId;
    bool fulfilled;
    // HMAC commitment to the evidence, off-chain delivery only (attest, D43)
    bytes32 evidenceCommitment;
}

// EIP-712 voucher signed by a TERMS_APPROVER (D24, D46, D56, D64, D122). The seller's acceptance is a separate
// EIP-712 type, SellerAcceptance(bytes32 escrowId, bytes32 termsCommitment) (D74).
struct Voucher {
    // CREATE2 salt and receivable token id (D72)
    bytes32 escrowId;
    // buyer's smart account; must be the msg.sender of createEscrow (D46)
    address buyer;
    // seller's smart account; signs the acceptance (D74)
    address seller;
    // wallet holding the ARBITER role (D56)
    address arbiter;
    // HMAC of the terms; no personal data on-chain (D43)
    bytes32 termsCommitment;
    // BRL with 6 decimals, a multiple of CENT
    uint256 paymentAmount;
    CounterpartKind deliveryKind;
    AssetStandard deliveryStandard;
    address deliveryAsset;
    uint256 deliveryAmountOrId;
    // deadline to fulfill both counterparts (D51)
    uint64 deadline;
    // voucher expiry (D61)
    uint64 voucherDeadline;
    // implementation group; must be the active group (D122, PROP-33)
    uint32 groupId;
}
