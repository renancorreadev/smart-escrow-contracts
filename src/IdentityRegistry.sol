// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {
    AccessManagedUpgradeable
} from "@openzeppelin/contracts-upgradeable/access/manager/AccessManagedUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {UUPSUpgradeable} from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";

import {IEscrowFactory} from "./interfaces/IEscrowFactory.sol";
import {IIdentityRegistry} from "./interfaces/IIdentityRegistry.sol";

/// @title On-chain KYC registry
/// @notice Stores, per address, only the expiry of its KYC (D26, D43, D72). The KYC expires on its own once the expiry
/// passes; readers query `isVerified` at the moment they need it.
/// @dev UUPS behind an ERC1967Proxy, administered through the AccessManager:
/// - `setKyc` and `revokeKyc` are bound to KYC_REGISTRAR by the deployment (D96);
/// - `upgradeToAndCall` keeps the AccessManager default, ADMIN_ROLE, held by the Timelock (D21);
/// - the global pause lives in the factory (D68): registering is blocked while paused, revoking is not (D91).
/// @custom:security The contract does not know who a person is: it trusts the KYC_REGISTRAR, which only registers from
/// an authenticated message of the bank's KYC system (T37).
contract IdentityRegistry is Initializable, AccessManagedUpgradeable, UUPSUpgradeable, IIdentityRegistry {
    /// @custom:storage-location erc7201:smartescrow.storage.IdentityRegistry
    struct IdentityRegistryStorage {
        mapping(address account => uint64 expiry) validUntil;
    }

    // keccak256(abi.encode(uint256(keccak256("smartescrow.storage.IdentityRegistry")) - 1)) & ~bytes32(uint256(0xff))
    bytes32 private constant STORAGE_LOCATION = 0x5d4d2bf0e685c4c16d0c1594f1baf8b38ff5d1a3914d3d7ba0aa966956c5c100;

    /// @notice Factory that holds the global pause (D68). Immutable in the implementation (PROP-22): changing it requires
    /// an upgrade through the Timelock.
    IEscrowFactory public immutable FACTORY;

    /// @param factory Predicted address of the EscrowFactory proxy (deployment step n12).
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor(address factory) {
        if (factory == address(0)) revert InvalidAccount(factory);
        FACTORY = IEscrowFactory(factory);
        _disableInitializers();
    }

    /// @notice Initializes the proxy with its AccessManager.
    /// @param accessManager AccessManager that authorizes every restricted function.
    function initialize(address accessManager) external initializer {
        if (accessManager == address(0)) revert InvalidAccount(accessManager);
        __AccessManaged_init(accessManager);
    }

    /// @inheritdoc IIdentityRegistry
    /// @dev The only external calls before the event are the AccessManager check of `restricted` (governance contract)
    /// and `FACTORY.paused()`, a view function compiled to STATICCALL. Neither can re-enter with a state change, so the
    /// event order seen off-chain cannot be reordered.
    function setKyc(address account, uint64 expiry) external restricted {
        if (FACTORY.paused()) revert EnforcedPause();
        if (account == address(0)) revert InvalidAccount(account);
        // Expiries are measured in days; validator timestamp drift (seconds, permissioned QBFT) does not matter.
        // slither-disable-next-line timestamp
        if (expiry <= block.timestamp) revert InvalidValidUntil(expiry); // forge-lint: disable-line(block-timestamp)

        _getStorage().validUntil[account] = expiry;
        // forge-lint: disable-next-line(reentrancy-events)
        emit KycSet(account, expiry);
    }

    /// @inheritdoc IIdentityRegistry
    /// @dev Idempotent (D104): revoking an account without KYC succeeds and emits the event again. Allowed while paused
    /// (D91). The only external call before the event is the AccessManager check of `restricted`.
    function revokeKyc(address account) external restricted {
        if (account == address(0)) revert InvalidAccount(account);

        _getStorage().validUntil[account] = 0;
        // forge-lint: disable-next-line(reentrancy-events)
        emit KycRevoked(account);
    }

    /// @inheritdoc IIdentityRegistry
    function isVerified(address account) external view returns (bool verified) {
        // Same expiry rule as setKyc; drift of a few seconds is irrelevant for a KYC that lasts days.
        // slither-disable-next-line timestamp
        return _getStorage().validUntil[account] > block.timestamp; // forge-lint: disable-line(block-timestamp)
    }

    /// @inheritdoc IIdentityRegistry
    function validUntil(address account) external view returns (uint64 expiry) {
        return _getStorage().validUntil[account];
    }

    /// @dev Upgrades go through the AccessManager: by default `upgradeToAndCall` requires ADMIN_ROLE (the Timelock).
    function _authorizeUpgrade(address) internal override restricted {}

    function _getStorage() private pure returns (IdentityRegistryStorage storage $) {
        assembly {
            $.slot := STORAGE_LOCATION
        }
    }
}
