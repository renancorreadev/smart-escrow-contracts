// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import {BrlToken} from "../../../../../src/BrlToken.sol";
import {IBrlToken} from "../../../../../src/interfaces/IBrlToken.sol";
import {BrlTokenHarness} from "../../../../harness/BrlTokenHarness.sol";
import {BrlToken_Base_Test} from "../BrlToken.Base.t.sol";

/// @dev Mirrors circulation.tree; every leaf is one test. BRL never circulates (D76, I-C14).
contract Circulation_BrlToken_Integration_Concrete_Test is BrlToken_Base_Test {
    function setUp() public override {
        BrlToken_Base_Test.setUp();
        vm.prank(escrow);
        brl.mint(amount);
    }

    /// @dev Traceability: test_RevertWhen_BrlTransfer. Even the escrow holding the balance cannot move it.
    function test_RevertWhen_Transfer() external {
        vm.expectRevert(IBrlToken.TransferDisabled.selector);
        vm.prank(escrow);
        brl.transfer(seller, amount);
    }

    function test_RevertWhen_TransferFrom() external {
        vm.expectRevert(IBrlToken.TransferDisabled.selector);
        vm.prank(escrow);
        brl.transferFrom(escrow, seller, amount);
    }

    /// @dev Traceability: test_RevertWhen_BrlApprove. No allowance can ever be created.
    function test_RevertWhen_Approve() external {
        vm.expectRevert(IBrlToken.TransferDisabled.selector);
        vm.prank(escrow);
        brl.approve(seller, amount);
        assertEq(brl.allowance(escrow, seller), 0);
    }

    /// @dev Defense in depth: the internal transfer route, unreachable from outside, is also closed by `_update`.
    function test_RevertWhen_UpdateMovesTokensBetweenTwoAccounts() external {
        BrlTokenHarness harness = BrlTokenHarness(
            address(
                new ERC1967Proxy(
                    address(new BrlTokenHarness(address(factory))),
                    abi.encodeCall(BrlToken.initialize, (address(accessManager)))
                )
            )
        );
        vm.prank(escrow);
        harness.mint(amount);

        vm.expectRevert(IBrlToken.TransferDisabled.selector);
        harness.exposedTransfer(escrow, seller, amount);
        assertEq(harness.balanceOf(escrow), amount);
    }
}
