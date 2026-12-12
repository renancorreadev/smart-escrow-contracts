// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @title BRL receipt token
/// @notice Represents 1:1 the reais frozen in the pooled account for each deal (D75, D76, D80, D83). It only moves
/// between an escrow and nowhere: a registered escrow mints to itself and burns from its own balance.
/// @dev `transfer`, `transferFrom` and `approve` always revert with `TransferDisabled`. No ERC20Permit.
/// @custom:security The backing is off-chain (balance frozen at the bank). The contract guarantees that only a
/// registered escrow mints, and fundPayment requires the BRL_MINTER role; off-chain reconciliation checks
/// totalSupply against the frozen reais (I-O13).
interface IBrlToken is IERC20 {
    /// @notice Any transfer or approval attempt.
    error TransferDisabled();
    /// @notice The caller is not an escrow registered in the factory.
    error NotEscrow(address caller);
    /// @notice Minting zero.
    error InvalidAmount(uint256 amount);
    /// @notice Zero address given for the factory (constructor) or the AccessManager (`initialize`).
    error InvalidAccount(address account);

    /// @notice Mints `amount` to the calling escrow itself.
    /// @dev Registered escrow only (`factory.isEscrow(msg.sender)`); the pause is checked in fundPayment.
    /// @param amount Amount in BRL with 6 decimals.
    function mint(uint256 amount) external;

    /// @notice Burns `amount` from the calling escrow's own balance.
    /// @dev Registered escrow only.
    /// @param amount Amount in BRL with 6 decimals.
    function burn(uint256 amount) external;
}
