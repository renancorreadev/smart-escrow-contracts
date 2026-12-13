// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";

import {Constants} from "../../src/libraries/Constants.sol";
import {FeeMath} from "../../src/libraries/FeeMath.sol";

/// @title FeeMath symbolic properties (Halmos)
/// @notice For EVERY payment amount (a multiple of CENT) and every fee up to the cap (D64, D69, D90, I-C2, I-C3).
/// @dev Run with `halmos --match-contract Symbolic`; forge ignores `check_` functions.
contract FeeMath_Symbolic_Test is Test {
    /// @dev At the cap and default fee (100 bps): the fee is a whole number of cents, never above the exact percentage,
    /// at most one cent below it, and the holder's net plus the fee is the amount.
    function check_FeeAtTheCap(uint256 cents) external pure {
        _checkFee(cents, Constants.MAX_FEE_BPS);
    }

    /// @dev Same property at an intermediate fee.
    function check_FeeAtHalfTheCap(uint256 cents) external pure {
        _checkFee(cents, 50);
    }

    /// @dev Same property at the smallest non-zero fee, where rounding to the cent matters most.
    function check_FeeAtOneBasisPoint(uint256 cents) external pure {
        _checkFee(cents, 1);
    }

    /// @dev The fee is fixed per proof so the multiplication is by a constant: with both operands symbolic the
    /// arithmetic is non-linear and the solver times out (docs/security/symbolic.md). All fees from 0 to the cap are
    /// covered by the fuzz test testFuzz_Settle_FeeConservation.
    function _checkFee(uint256 cents, uint16 bps) private pure {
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
