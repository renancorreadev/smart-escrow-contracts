// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";

import {Constants} from "../../src/libraries/Constants.sol";
import {FeeMath} from "../../src/libraries/FeeMath.sol";

/// @title FeeMath symbolic properties (Halmos)
/// @notice Only what the solver proves within its limits. The full rounding and conservation property
/// (`fee + net == amount`, fee a whole number of cents, never above the exact percentage) timed out at 300 s per
/// assertion in Halmos 0.3.3, with the fee symbolic and with the fee fixed: 256-bit division is too hard for the
/// SMT solver. That property is covered by testFuzz_Settle_FeeConservation and the value-flow invariants
/// (docs/security/symbolic.md).
/// @dev Run with `halmos --match-contract Symbolic`; forge ignores `check_` functions.
contract FeeMath_Symbolic_Test is Test {
    /// @dev A zero fee charges nothing, whatever the amount.
    function check_ZeroFeeChargesNothing(uint256 amount) external pure {
        vm.assume(amount <= type(uint256).max / Constants.MAX_FEE_BPS);
        assert(FeeMath.fee(amount, 0) == 0);
    }
}
