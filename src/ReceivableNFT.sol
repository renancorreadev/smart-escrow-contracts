// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {
    AccessManagedUpgradeable
} from "@openzeppelin/contracts-upgradeable/access/manager/AccessManagedUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {UUPSUpgradeable} from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import {ERC721Upgradeable} from "@openzeppelin/contracts-upgradeable/token/ERC721/ERC721Upgradeable.sol";

import {IEscrow} from "./interfaces/IEscrow.sol";
import {IEscrowFactory} from "./interfaces/IEscrowFactory.sol";
import {IIdentityRegistry} from "./interfaces/IIdentityRegistry.sol";
import {IReceivableNFT} from "./interfaces/IReceivableNFT.sol";
import {Constants} from "./libraries/Constants.sol";

/// @title Seller receivable
/// @notice ERC-721 with `tokenId = uint256(escrowId)`: whoever holds the token receives the deal's payment (D7, D72).
/// The deal's escrow mints it to the seller when the deal is created and burns it when the deal ends. In between, the
/// receivable can be assigned, but only to an account with valid KYC (D26, D104), outside the escrow's lock (dispute,
/// 3-day window before the deadline, settlement hold: D60, PROP-38) and never while the system is paused (D91).
/// @dev UUPS behind an ERC1967Proxy, administered through the AccessManager:
/// - `mint` and `burn` are not `restricted`: the caller must be a registered escrow (D7);
/// - `upgradeToAndCall` keeps the AccessManager default, ADMIN_ROLE, held by the Timelock;
/// - `approve` and `setApprovalForAll` are unrestricted (D104): approving moves nothing.
/// Every ownership change ends in `_update`, where the rules run before `super._update` and before the
/// `onERC721Received` callback of `safeTransferFrom`, so no route skips them.
/// @custom:security The rules trust three contracts: the factory (registry and pause), the IdentityRegistry (KYC) and
/// the token's escrow (lock). All three are upgraded only through the Timelock. A reentrant receiver can only start a
/// new transfer, which goes through the same rules.
contract ReceivableNFT is Initializable, ERC721Upgradeable, AccessManagedUpgradeable, UUPSUpgradeable, IReceivableNFT {
    /// @custom:storage-location erc7201:smartescrow.storage.ReceivableNFT
    struct ReceivableNFTStorage {
        mapping(uint256 tokenId => address escrow) escrowOf;
    }

    // keccak256(abi.encode(uint256(keccak256("smartescrow.storage.ReceivableNFT")) - 1)) & ~bytes32(uint256(0xff))
    bytes32 private constant STORAGE_LOCATION = 0xc21afa408d07e5ba7f8ecb3d01c4dfe117b2e59c5d6c6a7bde334eff3fefea00;

    /// @notice Factory that registers escrows and holds the global pause (D68). Immutable in the implementation
    /// (PROP-22): changing it requires an upgrade through the Timelock.
    IEscrowFactory public immutable FACTORY;
    /// @notice KYC registry read for every recipient (D26). Immutable in the implementation (PROP-22).
    IIdentityRegistry public immutable IDENTITY_REGISTRY;

    /// @param factory Predicted address of the EscrowFactory proxy (deployment step n12).
    /// @param identityRegistry Address of the IdentityRegistry proxy.
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor(address factory, address identityRegistry) {
        if (factory == address(0)) revert InvalidAccount(factory);
        if (identityRegistry == address(0)) revert InvalidAccount(identityRegistry);
        FACTORY = IEscrowFactory(factory);
        IDENTITY_REGISTRY = IIdentityRegistry(identityRegistry);
        _disableInitializers();
    }

    /// @notice Initializes the proxy with its AccessManager, name and symbol (OPEN-33).
    /// @param accessManager AccessManager that authorizes upgrades.
    function initialize(address accessManager) external initializer {
        if (accessManager == address(0)) revert InvalidAccount(accessManager);
        __ERC721_init(Constants.RECEIVABLE_NAME, Constants.RECEIVABLE_SYMBOL);
        __AccessManaged_init(accessManager);
    }

    /// @inheritdoc IReceivableNFT
    /// @dev Called from Escrow.initialize. The external calls are view functions of the factory and of the registered
    /// escrow (STATICCALL). `_mint` has no receiver callback; the seller's KYC is checked in `_update` (D104). A
    /// second mint for the same deal reverts with ERC721InvalidSender.
    function mint(address seller) external returns (uint256 tokenId) {
        if (!FACTORY.isEscrow(msg.sender)) revert NotEscrow(msg.sender);
        tokenId = uint256(IEscrow(msg.sender).escrowId());
        _getStorage().escrowOf[tokenId] = msg.sender;
        // No _safeMint on purpose: a receiver callback in the middle of Escrow.initialize would let the seller's account
        // re-enter the deal creation. Holding the token needs no callback; transfers use the standard ERC-721 routes.
        // forge-lint: disable-next-line(unsafe-oz-erc721-mint)
        _mint(seller, tokenId);
    }

    /// @inheritdoc IReceivableNFT
    /// @dev Called when the deal ends (settle, refund, reversal). Burns whoever holds the token, with no lock, pause or
    /// KYC rule: the deal's outcome decides, not the holder. The registry check comes first, so an account without
    /// code gets NotEscrow instead of a failed decode.
    function burn() external {
        if (!FACTORY.isEscrow(msg.sender)) revert NotEscrow(msg.sender);
        uint256 tokenId = uint256(IEscrow(msg.sender).escrowId());
        ReceivableNFTStorage storage $ = _getStorage();
        if ($.escrowOf[tokenId] != msg.sender) revert NotEscrow(msg.sender);
        delete $.escrowOf[tokenId];
        _burn(tokenId);
    }

    /// @inheritdoc IReceivableNFT
    function escrowOf(uint256 tokenId) external view returns (address escrow) {
        return _getStorage().escrowOf[tokenId];
    }

    /// @dev Single choke point of mint, burn and the three transfer routes. Order: pause and lock (transfers only),
    /// then the recipient's KYC (mint and transfers), then the ERC-721 authorization in `super._update`. The external
    /// calls are view functions (STATICCALL) of the factory, the token's escrow and the registry.
    function _update(address to, uint256 tokenId, address auth) internal override returns (address) {
        address from = _ownerOf(tokenId);
        if (from != address(0) && to != address(0)) {
            if (FACTORY.paused()) revert EnforcedPause();
            if (IEscrow(_getStorage().escrowOf[tokenId]).isReceivableTransferLocked()) {
                revert ReceivableLocked(tokenId);
            }
        }
        if (to != address(0) && !IDENTITY_REGISTRY.isVerified(to)) revert RecipientNotVerified(to);
        return super._update(to, tokenId, auth);
    }

    /// @dev Upgrades go through the AccessManager: by default `upgradeToAndCall` requires ADMIN_ROLE (the Timelock).
    function _authorizeUpgrade(address) internal override restricted {}

    function _getStorage() private pure returns (ReceivableNFTStorage storage $) {
        assembly {
            $.slot := STORAGE_LOCATION
        }
    }
}
