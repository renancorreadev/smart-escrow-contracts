// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Constants} from "../../../src/libraries/Constants.sol";
import {BaseTest} from "../../utils/BaseTest.sol";

/// @title Constants
/// @notice Pins the approved values of the constants catalog and the relations between them.
contract ConstantsTest is BaseTest {
    function test_Constants_FeeValues() public pure {
        assertEq(Constants.MAX_FEE_BPS, 100, "D69");
        assertEq(Constants.DEFAULT_FEE_BPS, 100, "D65");
        assertEq(Constants.BPS_DENOMINATOR, 10_000);
        assertLe(Constants.DEFAULT_FEE_BPS, Constants.MAX_FEE_BPS);
    }

    function test_Constants_BrlUnits() public pure {
        assertEq(Constants.BRL_DECIMALS, 6, "D83");
        assertEq(Constants.CENT, 1e4, "D90");
        // BRL 0.01 with 6 decimals
        assertEq(Constants.CENT, 10 ** (Constants.BRL_DECIMALS - 2));
        assertEq(Constants.BRL_NAME, "BRL", "D80");
        assertEq(Constants.BRL_SYMBOL, "BRL", "D80");
    }

    function test_Constants_Periods() public pure {
        assertEq(Constants.ARBITRATION_PERIOD, 24 days, "D54");
        assertEq(Constants.RECEIVABLE_LOCK_WINDOW, 3 days, "D60");
        assertEq(Constants.GOVERNANCE_DELAY, 48 hours, "D8");
    }

    function test_Constants_SettlementHoldBounds() public pure {
        assertEq(Constants.MIN_SETTLEMENT_HOLD, 1 days, "PROP-32");
        assertEq(Constants.MAX_SETTLEMENT_HOLD, 30 days, "PROP-32");
        assertEq(Constants.DEFAULT_SETTLEMENT_HOLD, 5 days, "D133");
        assertGe(Constants.DEFAULT_SETTLEMENT_HOLD, Constants.MIN_SETTLEMENT_HOLD);
        assertLe(Constants.DEFAULT_SETTLEMENT_HOLD, Constants.MAX_SETTLEMENT_HOLD);
    }

    function test_Constants_ReceivableMetadata() public pure {
        assertEq(Constants.RECEIVABLE_NAME, "Smart Escrow Receivable", "OPEN-33");
        assertEq(Constants.RECEIVABLE_SYMBOL, "SERCV", "OPEN-33");
    }

    function test_Constants_AuditMaxBatchSize() public pure {
        assertEq(Constants.AUDIT_MAX_BATCH_SIZE, 1_000_000, "OPEN-32");
    }

    function test_Constants_Eip712Domain() public pure {
        assertEq(Constants.EIP712_NAME, "SmartEscrowFactory");
        assertEq(Constants.EIP712_VERSION, "1");
    }

    /// @dev The maximum fee on any multiple of CENT never exceeds the amount itself (conservation, I-C2).
    function testFuzz_Constants_MaxFeeNeverExceedsAmount(uint256 cents) public pure {
        cents = bound(cents, 1, type(uint64).max);
        uint256 amount = cents * Constants.CENT;
        uint256 fee = amount * Constants.MAX_FEE_BPS / Constants.BPS_DENOMINATOR;
        assertLe(fee, amount);
    }

    function test_Helpers_BrlAndSkip() public {
        assertEq(_brl(5000), 5000 * 1e6);
        uint256 start = vm.getBlockTimestamp();
        _skip(1 days);
        assertEq(vm.getBlockTimestamp(), start + 1 days);
    }
}
