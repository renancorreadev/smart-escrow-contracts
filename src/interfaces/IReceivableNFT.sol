// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

/// @title Seller receivable
/// @notice ERC-721 with `tokenId = uint256(escrowId)`: whoever holds the token receives the deal's payment (D7).
/// @dev A transfer requires the recipient's KYC (D26, D104), honors the dispute lock, the 3-day window (D60) and the
/// settlement hold (PROP-38), and is blocked by the global pause (D91). The restrictions live in `_update`, before
/// the receiver callback.
interface IReceivableNFT is IERC721 {
    /// @notice The caller is not a registered escrow (or not the token's escrow).
    error NotEscrow(address caller);
    /// @notice Transfer attempted while the escrow holds a lock.
    error ReceivableLocked(uint256 tokenId);
    /// @notice The recipient has no valid KYC.
    error RecipientNotVerified(address to);
    /// @notice Zero address given for the factory, the registry (constructor) or the AccessManager (`initialize`).
    error InvalidAccount(address account);
    /// @notice The system is paused (D91). Same selector as OpenZeppelin's Pausable error.
    error EnforcedPause();

    /// @notice Mints the receivable of the calling escrow's deal to `seller`.
    /// @dev Registered escrow only; `tokenId = uint256(IEscrow(msg.sender).escrowId())`.
    /// @param seller Seller of the deal.
    /// @return tokenId Id of the receivable.
    function mint(address seller) external returns (uint256 tokenId);

    /// @notice Burns the calling escrow's receivable.
    /// @dev Only the escrow that owns the token.
    function burn() external;

    /// @notice Escrow of the deal behind `tokenId` (zero if it does not exist).
    /// @param tokenId Id of the receivable.
    /// @return escrow Escrow address.
    function escrowOf(uint256 tokenId) external view returns (address escrow);
}
