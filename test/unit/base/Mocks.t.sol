// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IEscrow} from "../../../src/interfaces/IEscrow.sol";
import {IEscrowFactory} from "../../../src/interfaces/IEscrowFactory.sol";
import {MockEscrow} from "../../mocks/MockEscrow.sol";
import {BaseTest} from "../../utils/BaseTest.sol";

/// @title Mocks respondem pela ABI real
/// @notice Os satelites chamam a factory e o escrow pelas interfaces reais. Se um mock divergir da interface, os
/// testes dos satelites passariam contra uma ABI que nao existe; estes testes falham antes.
contract MocksTest is BaseTest {
    function test_MockEscrowFactory_AnswersThroughInterface() public {
        IEscrowFactory asInterface = IEscrowFactory(address(factory));
        assertFalse(asInterface.isEscrow(stranger));
        assertFalse(asInterface.paused());
        assertEq(asInterface.totalPausedDuration(), 0);

        factory.setEscrow(stranger, true);
        factory.setPaused(true);
        factory.setTotalPausedDuration(3 days);

        assertTrue(asInterface.isEscrow(stranger));
        assertTrue(asInterface.paused());
        assertEq(asInterface.totalPausedDuration(), 3 days);
    }

    function test_MockEscrow_AnswersThroughInterface() public {
        bytes32 id = keccak256("negociacao-1");
        MockEscrow escrow = new MockEscrow(id);
        IEscrow asInterface = IEscrow(address(escrow));
        assertEq(asInterface.escrowId(), id);
        assertFalse(asInterface.isReceivableTransferLocked());

        escrow.setReceivableTransferLocked(true);
        assertTrue(asInterface.isReceivableTransferLocked());
    }
}
