// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

/// @title Audit trail anchor
/// @notice Stores, in sequence and without gaps, the Merkle roots of the off-chain audit records (D28, D73, D104).
/// @dev The AuditVerifier recomputes the root of a range and compares it with `rootOf(toSeq)`.
interface IAuditAnchor {
    /// @notice Range [`fromSeq`, `toSeq`] anchored with root `merkleRoot`.
    event Anchored(uint64 indexed fromSeq, uint64 indexed toSeq, bytes32 merkleRoot);

    /// @notice The range does not start right after the last anchored one.
    error NonSequentialAnchor(uint64 expectedFromSeq, uint64 fromSeq);
    /// @notice `toSeq` is lower than `fromSeq`.
    error InvalidRange(uint64 fromSeq, uint64 toSeq);
    /// @notice The root is zero.
    error EmptyRoot();
    /// @notice Zero address (the AccessManager at initialization).
    error InvalidAccount(address account);

    /// @notice Anchors the root of the range [`fromSeq`, `toSeq`].
    /// @dev AUDIT_ANCHOR role; allowed while paused. Requires `fromSeq == lastToSeq() + 1`.
    /// @param merkleRoot Merkle root of the records in the range.
    /// @param fromSeq First sequence number of the range.
    /// @param toSeq Last sequence number of the range.
    function anchor(bytes32 merkleRoot, uint64 fromSeq, uint64 toSeq) external;

    /// @notice Last anchored sequence number (zero before the first anchor).
    /// @return seq Last `toSeq`.
    function lastToSeq() external view returns (uint64 seq);

    /// @notice Root of the range ending at `toSeq` (zero if it does not exist).
    /// @param toSeq Last sequence number of the range.
    /// @return root Merkle root.
    function rootOf(uint64 toSeq) external view returns (bytes32 root);
}
