// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

/// @title Smart Escrow constants
/// @notice Approved values from the LLD constants catalog (smart-escrow:
/// docs/architecture/solidity/catalogs/constants.md). The backend, the signer and the deploy scripts use the same
/// values.
/// @dev DEFAULT_* values are the initial ones passed at deployment; afterwards the Timelock governs them within their
/// bounds. test/unit/base/Constants.t.sol pins every value.
library Constants {
    /// @notice Platform fee cap, in basis points (D69). Equal to the initial fee.
    uint16 internal constant MAX_FEE_BPS = 100;
    /// @notice Initial platform fee, in basis points (D65).
    uint16 internal constant DEFAULT_FEE_BPS = 100;
    /// @notice Basis points denominator.
    uint256 internal constant BPS_DENOMINATOR = 10_000;

    /// @notice Decimals of the BRL token (D83).
    uint8 internal constant BRL_DECIMALS = 6;
    /// @notice BRL 0.01 in token units: every payment amount and every fee is a multiple of it (D90).
    uint256 internal constant CENT = 1e4;
    /// @notice Name of the receipt token (D80).
    string internal constant BRL_NAME = "BRL";
    /// @notice Symbol of the receipt token (D80).
    string internal constant BRL_SYMBOL = "BRL";

    /// @notice Name of the seller receivable NFT (OPEN-33).
    string internal constant RECEIVABLE_NAME = "Smart Escrow Receivable";
    /// @notice Symbol of the seller receivable NFT (OPEN-33).
    string internal constant RECEIVABLE_SYMBOL = "SERCV";

    /// @notice Arbitration period from the moment a dispute is opened, excluding paused time (D54, D94).
    uint64 internal constant ARBITRATION_PERIOD = 24 days;
    /// @notice Window before the deadline during which the receivable cannot be transferred (D60).
    uint64 internal constant RECEIVABLE_LOCK_WINDOW = 3 days;

    /// @notice Lower bound of the settlement hold before settle (D133, PROP-32).
    uint32 internal constant MIN_SETTLEMENT_HOLD = 1 days;
    /// @notice Upper bound of the settlement hold before settle (D133, PROP-32).
    uint32 internal constant MAX_SETTLEMENT_HOLD = 30 days;
    /// @notice Initial settlement hold. Laboratory value: compliance confirms it before production (D133).
    uint32 internal constant DEFAULT_SETTLEMENT_HOLD = 5 days;

    /// @notice Maximum number of audit events in one anchored batch (OPEN-32). It bounds how far one call can move
    /// the sequence, so a compromised AUDIT_ANCHOR key cannot exhaust the uint64 sequence and block later anchors.
    uint64 internal constant AUDIT_MAX_BATCH_SIZE = 1_000_000;

    /// @notice Timelock delay for governance operations (D8, D41).
    uint256 internal constant GOVERNANCE_DELAY = 48 hours;

    /// @notice EIP-712 domain name of the factory (voucher and seller acceptance).
    string internal constant EIP712_NAME = "SmartEscrowFactory";
    /// @notice EIP-712 domain version of the factory.
    string internal constant EIP712_VERSION = "1";
}
