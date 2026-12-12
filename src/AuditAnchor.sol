// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {
    AccessManagedUpgradeable
} from "@openzeppelin/contracts-upgradeable/access/manager/AccessManagedUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {UUPSUpgradeable} from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";

import {IAuditAnchor} from "./interfaces/IAuditAnchor.sol";
import {Constants} from "./libraries/Constants.sol";

/// @title Audit trail anchor
/// @notice Stores the Merkle root of every batch of the off-chain audit trail, in one contiguous sequence starting at
/// 1 (D28, D73, D104). An anchored root proves that the batch existed at that block and that none of its events was
/// changed afterwards; it does not prove that the events are true, nor anything after the last anchor (T21).
/// @dev UUPS behind an ERC1967Proxy, administered through the AccessManager:
/// - `anchor` is bound to AUDIT_ANCHOR by the deployment (D96);
/// - `upgradeToAndCall` keeps the AccessManager default, ADMIN_ROLE, held by the Timelock (D73);
/// - no pause check (D91): the audit trail must keep working during an incident, when it matters most.
/// @custom:security A compromised AUDIT_ANCHOR key can anchor a false root; the next AuditVerifier run diverges and
/// alerts, and the Safe revokes the role without delay (D101). It cannot rewrite a range already anchored, and the
/// batch size limit keeps it from exhausting the sequence (OPEN-32).
contract AuditAnchor is Initializable, AccessManagedUpgradeable, UUPSUpgradeable, IAuditAnchor {
    /// @custom:storage-location erc7201:smartescrow.storage.AuditAnchor
    struct AuditAnchorStorage {
        uint64 lastToSeq;
        mapping(uint64 toSeq => bytes32 root) rootOf;
    }

    // keccak256(abi.encode(uint256(keccak256("smartescrow.storage.AuditAnchor")) - 1)) & ~bytes32(uint256(0xff))
    bytes32 private constant STORAGE_LOCATION = 0x1ecb8e9dee802e0f375bf31d3508f4396b3ce54a89a18a0998481549ae789100;

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    /// @notice Initializes the proxy with its AccessManager.
    /// @param accessManager AccessManager that authorizes every restricted function.
    function initialize(address accessManager) external initializer {
        if (accessManager == address(0)) revert InvalidAccount(accessManager);
        __AccessManaged_init(accessManager);
    }

    /// @inheritdoc IAuditAnchor
    /// @dev The only external call before the event is the AccessManager check of `restricted` (governance contract),
    /// so the event order seen off-chain cannot be reordered. A retry of the same batch reverts with
    /// NonSequentialAnchor, which makes resubmission harmless.
    function anchor(bytes32 merkleRoot, uint64 fromSeq, uint64 toSeq) external restricted {
        if (merkleRoot == bytes32(0)) revert EmptyRoot();
        AuditAnchorStorage storage $ = _getStorage();
        uint64 expectedFromSeq = $.lastToSeq + 1;
        if (fromSeq != expectedFromSeq) revert NonSequentialAnchor(expectedFromSeq, fromSeq);
        if (toSeq < fromSeq) revert InvalidRange(fromSeq, toSeq);
        // Cannot underflow: toSeq >= fromSeq. Bounds how far one call moves the sequence (OPEN-32).
        uint64 size = toSeq - fromSeq + 1;
        if (size > Constants.AUDIT_MAX_BATCH_SIZE) revert BatchTooLarge(size, Constants.AUDIT_MAX_BATCH_SIZE);

        $.rootOf[toSeq] = merkleRoot;
        $.lastToSeq = toSeq;
        // forge-lint: disable-next-line(reentrancy-events)
        emit Anchored(fromSeq, toSeq, merkleRoot);
    }

    /// @inheritdoc IAuditAnchor
    function lastToSeq() external view returns (uint64 seq) {
        return _getStorage().lastToSeq;
    }

    /// @inheritdoc IAuditAnchor
    function rootOf(uint64 toSeq) external view returns (bytes32 root) {
        return _getStorage().rootOf[toSeq];
    }

    /// @dev Upgrades go through the AccessManager: by default `upgradeToAndCall` requires ADMIN_ROLE (the Timelock).
    function _authorizeUpgrade(address) internal override restricted {}

    function _getStorage() private pure returns (AuditAnchorStorage storage $) {
        assembly {
            $.slot := STORAGE_LOCATION
        }
    }
}
