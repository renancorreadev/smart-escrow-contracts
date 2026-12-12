// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {
    AssetStandard,
    CounterpartKind,
    Outcome,
    RefundReason,
    State,
    VoucherStatus
} from "../../../src/types/EscrowTypes.sol";
import {BaseTest} from "../../utils/BaseTest.sol";

/// @title Enum order
/// @notice The indexer and the backend decode every enum as a uint8: reordering values breaks both without any
/// compilation error.
contract TypesTest is BaseTest {
    function test_State_Order() public pure {
        assertEq(uint8(State.Active), 0);
        assertEq(uint8(State.Ready), 1);
        assertEq(uint8(State.Disputed), 2);
        assertEq(uint8(State.PaymentHeld), 3);
        assertEq(uint8(State.Settled), 4);
        assertEq(uint8(State.Refunded), 5);
        assertEq(uint8(type(State).max), 5);
    }

    function test_CounterpartKind_Order() public pure {
        assertEq(uint8(CounterpartKind.OnChain), 0);
        assertEq(uint8(CounterpartKind.OffChain), 1);
        assertEq(uint8(type(CounterpartKind).max), 1);
    }

    function test_AssetStandard_Order() public pure {
        assertEq(uint8(AssetStandard.None), 0);
        assertEq(uint8(AssetStandard.ERC20), 1);
        assertEq(uint8(AssetStandard.ERC721), 2);
        assertEq(uint8(type(AssetStandard).max), 2);
    }

    function test_Outcome_Order() public pure {
        assertEq(uint8(Outcome.DeliveryFulfilled), 0);
        assertEq(uint8(Outcome.Refund), 1);
        assertEq(uint8(type(Outcome).max), 1);
    }

    function test_RefundReason_Order() public pure {
        assertEq(uint8(RefundReason.DeadlinePassed), 0);
        assertEq(uint8(RefundReason.ArbiterDecision), 1);
        assertEq(uint8(RefundReason.ArbitrationExpired), 2);
        assertEq(uint8(RefundReason.PaymentReversed), 3);
        assertEq(uint8(type(RefundReason).max), 3);
    }

    function test_VoucherStatus_Order() public pure {
        assertEq(uint8(VoucherStatus.Unused), 0);
        assertEq(uint8(VoucherStatus.Used), 1);
        assertEq(uint8(VoucherStatus.Revoked), 2);
        assertEq(uint8(type(VoucherStatus).max), 2);
    }
}
