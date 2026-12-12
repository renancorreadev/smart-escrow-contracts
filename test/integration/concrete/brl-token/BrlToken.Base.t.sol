// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import {BrlToken} from "../../../../src/BrlToken.sol";
import {BaseTest} from "../../../utils/BaseTest.sol";

/// @title BrlToken test base
/// @notice Deploys the implementation and the ERC1967Proxy as the deployment will and registers one escrow in the
/// test factory. Holds the BTT modifiers (bulloak --skip-modifiers).
abstract contract BrlToken_Base_Test is BaseTest {
    BrlToken internal implementation;
    BrlToken internal brl;

    /// @dev Stands for an Escrow proxy registered by the factory; tests prank as it.
    address internal escrow;
    uint256 internal amount;

    function setUp() public virtual override {
        BaseTest.setUp();
        escrow = makeAddr("escrow");
        factory.setEscrow(escrow, true);
        amount = _brl(5000);

        implementation = new BrlToken(address(factory));
        ERC1967Proxy proxy =
            new ERC1967Proxy(address(implementation), abi.encodeCall(BrlToken.initialize, (address(accessManager))));
        brl = BrlToken(address(proxy));
        vm.label(address(brl), "BrlToken");
    }

    modifier whenCallerRegisteredEscrow() {
        vm.startPrank(escrow);
        _;
        vm.stopPrank();
    }

    modifier whenAmountNotZero() {
        _;
    }

    modifier whenAmountNotAboveBalance() {
        _;
    }
}
