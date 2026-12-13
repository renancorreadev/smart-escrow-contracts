// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Constants} from "./Constants.sol";

/// @title Platform fee arithmetic
/// @notice The fee charged at settlement, rounded down to the cent (D64, D69, D90). Kept in its own library so the
/// conservation property (`fee + net == amount`, fee a whole number of cents, never above the exact percentage) is
/// proved symbolically on this exact code (test/symbolic/FeeMath.symbolic.t.sol).
library FeeMath {
    /// @notice Fee of `amount` at `bps` basis points, rounded down to the cent. The remainder stays with the holder.
    /// @dev `(amount * bps / 10_000) / CENT * CENT`. Dividing by CENT before multiplying back is the rounding itself.
    /// @param amount Payment amount in BRL units (6 decimals).
    /// @param bps Fee in basis points, at most MAX_FEE_BPS.
    /// @return fee Fee in BRL units, a multiple of CENT.
    function fee(uint256 amount, uint16 bps) internal pure returns (uint256) {
        // slither-disable-start divide-before-multiply
        // forge-lint: disable-next-line(divide-before-multiply)
        return (amount * bps / Constants.BPS_DENOMINATOR) / Constants.CENT * Constants.CENT;
        // slither-disable-end divide-before-multiply
    }
}
