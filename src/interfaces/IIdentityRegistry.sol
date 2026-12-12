// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

/// @title On-chain KYC registry
/// @notice KYC status per address, without any personal data: only its expiry (D26, D43, D72).
/// @dev Read by the factory (parties), by the escrow (holder at settlement) and by the receivable (recipient of every
/// transfer).
interface IIdentityRegistry {
    /// @notice KYC registered or renewed until `validUntil`.
    event KycSet(address indexed account, uint64 validUntil);
    /// @notice KYC revoked before its expiry.
    event KycRevoked(address indexed account);

    /// @notice The expiry is not in the future.
    error InvalidValidUntil(uint64 validUntil);
    /// @notice Zero address.
    error InvalidAccount(address account);
    /// @notice The system is paused (D91). Same selector as OpenZeppelin's Pausable error.
    error EnforcedPause();

    /// @notice Registers or renews the KYC of `account` until `expiry`.
    /// @dev KYC_REGISTRAR role; blocked by the global pause.
    /// @param account Account (the party's smart account).
    /// @param expiry Timestamp at which the KYC stops being valid.
    function setKyc(address account, uint64 expiry) external;

    /// @notice Revokes the KYC of `account` immediately.
    /// @dev KYC_REGISTRAR role; allowed while paused (D91): revocation must always work.
    /// @param account Account to revoke.
    function revokeKyc(address account) external;

    /// @notice Whether `account` has a valid KYC now. It expires on its own, without a transaction (D104).
    /// @param account Account queried.
    /// @return verified True while `block.timestamp < validUntil(account)`.
    function isVerified(address account) external view returns (bool verified);

    /// @notice KYC expiry of `account` (zero if never registered or if revoked).
    /// @param account Account queried.
    /// @return expiry Timestamp at which the KYC stops being valid.
    function validUntil(address account) external view returns (uint64 expiry);
}
