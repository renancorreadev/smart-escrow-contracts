// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {IBrlToken} from "../../../../../src/interfaces/IBrlToken.sol";
import {BrlToken_Base_Test} from "../BrlToken.Base.t.sol";

/// @dev Mirrors burn.tree; every leaf is one test.
contract Burn_BrlToken_Integration_Concrete_Test is BrlToken_Base_Test {
    function setUp() public override {
        BrlToken_Base_Test.setUp();
        vm.prank(escrow);
        brl.mint(amount);
    }

    function test_RevertWhen_CallerNotRegisteredEscrow() external {
        vm.expectRevert(abi.encodeWithSelector(IBrlToken.NotEscrow.selector, stranger));
        vm.prank(stranger);
        brl.burn(amount);
    }

    function test_RevertWhen_AmountAboveBalance() external whenCallerRegisteredEscrow {
        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, escrow, amount, amount + 1)
        );
        brl.burn(amount + 1);
    }

    function test_WhenAmountNotAboveBalance() external whenCallerRegisteredEscrow {
        uint256 fee = _brl(50);

        // it should emit {Transfer} to the zero address.
        vm.expectEmit(address(brl));
        emit IERC20.Transfer(escrow, address(0), fee);

        brl.burn(fee);

        // it should decrease the escrow balance.
        assertEq(brl.balanceOf(escrow), amount - fee);
        // it should decrease the total supply.
        assertEq(brl.totalSupply(), amount - fee);
    }
}
