// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";

import {Constants} from "../../src/libraries/Constants.sol";
import {FeeMath} from "../../src/libraries/FeeMath.sol";

/// @title FeeMath symbolic properties (Halmos)
/// @notice For EVERY payment amount (a multiple of CENT) and every fee up to the cap (D64, D69, D90, I-C2, I-C3).
/// @dev Run with `halmos --match-contract Symbolic`; forge ignores `check_` functions.
contract FeeMath_Symbolic_Test is Test {
    /// @dev The fee is a whole number of cents, never above the exact percentage, at most one cent below it, and the
    /// holder's net plus the fee is the amount.
    function check_FeeRoundsDownToTheCentAndConserves(uint256 cents, uint16 bps) external pure {
        vm.assume(bps <= Constants.MAX_FEE_BPS);
        vm.assume(cents <= 1e30); // BRL 10^28: far above any real payment, no overflow in amount * bps
        uint256 amount = cents * Constants.CENT;

        uint256 fee = FeeMath.fee(amount, bps);
        uint256 exact = amount * bps / Constants.BPS_DENOMINATOR;

        assert(fee % Constants.CENT == 0);
        assert(fee <= exact);
        assert(exact - fee < Constants.CENT);
        assert(fee <= amount);
        assert((amount - fee) + fee == amount);
    }

    /// @dev A zero fee charges nothing, whatever the amount.
    function check_ZeroFeeChargesNothing(uint256 amount) external pure {
        vm.assume(amount <= type(uint256).max / Constants.MAX_FEE_BPS);
        assert(FeeMath.fee(amount, 0) == 0);
    }
}
