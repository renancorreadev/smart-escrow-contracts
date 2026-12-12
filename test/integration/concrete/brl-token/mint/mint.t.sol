// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {IBrlToken} from "../../../../../src/interfaces/IBrlToken.sol";
import {BrlToken_Base_Test} from "../BrlToken.Base.t.sol";

/// @dev Mirrors mint.tree; every leaf is one test.
contract Mint_BrlToken_Integration_Concrete_Test is BrlToken_Base_Test {
    /// @dev Traceability: test_RevertWhen_MintByNonEscrow (D82). The minter key alone cannot mint outside an escrow.
    function test_RevertWhen_CallerNotRegisteredEscrow() external {
        vm.expectRevert(abi.encodeWithSelector(IBrlToken.NotEscrow.selector, platformSigner));
        vm.prank(platformSigner);
        brl.mint(amount);
    }

    function test_RevertWhen_AmountZero() external whenCallerRegisteredEscrow {
        vm.expectRevert(abi.encodeWithSelector(IBrlToken.InvalidAmount.selector, 0));
        brl.mint(0);
    }

    function test_WhenAmountNotZero() external whenCallerRegisteredEscrow {
        // it should emit {Transfer} from the zero address.
        vm.expectEmit(address(brl));
        emit IERC20.Transfer(address(0), escrow, amount);

        brl.mint(amount);

        // it should increase the escrow balance.
        assertEq(brl.balanceOf(escrow), amount);
        // it should increase the total supply.
        assertEq(brl.totalSupply(), amount);
    }
}
