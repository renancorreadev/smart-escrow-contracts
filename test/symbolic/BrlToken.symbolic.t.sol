// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {AccessManager} from "@openzeppelin/contracts/access/manager/AccessManager.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {Test} from "forge-std/Test.sol";

import {BrlToken} from "../../src/BrlToken.sol";
import {MockEscrowFactory} from "../mocks/MockEscrowFactory.sol";

/// @title BrlToken symbolic properties (Halmos)
/// @notice BRL never circulates and only a registered escrow mints, for every caller, recipient and amount (D76, D82,
/// I-C14, T39).
contract BrlToken_Symbolic_Test is Test {
    address internal constant ESCROW = address(0xE5C);
    MockEscrowFactory internal factory;
    BrlToken internal brl;

    function setUp() public {
        factory = new MockEscrowFactory();
        factory.setEscrow(ESCROW, true);
        AccessManager manager = new AccessManager(address(this));
        brl = BrlToken(
            address(
                new ERC1967Proxy(
                    address(new BrlToken(address(factory))), abi.encodeCall(BrlToken.initialize, (address(manager)))
                )
            )
        );
        vm.prank(ESCROW);
        brl.mint(5000e6);
    }

    /// @dev No account can move BRL by transfer, transferFrom or approve, whatever the arguments.
    function check_NoCirculation(address caller, address from, address to, uint256 amount) external {
        uint256 supply = brl.totalSupply();
        uint256 escrowBalance = brl.balanceOf(ESCROW);

        vm.prank(caller);
        (bool transferOk,) = address(brl).call(abi.encodeCall(brl.transfer, (to, amount)));
        vm.prank(caller);
        (bool transferFromOk,) = address(brl).call(abi.encodeCall(brl.transferFrom, (from, to, amount)));
        vm.prank(caller);
        (bool approveOk,) = address(brl).call(abi.encodeCall(brl.approve, (to, amount)));

        assert(!transferOk && !transferFromOk && !approveOk);
        assert(brl.totalSupply() == supply);
        assert(brl.balanceOf(ESCROW) == escrowBalance);
    }

    /// @dev Only the registered escrow mints, and only to itself.
    function check_OnlyRegisteredEscrowMints(address caller, uint256 amount) external {
        vm.assume(caller != ESCROW);
        uint256 supply = brl.totalSupply();
        vm.prank(caller);
        (bool ok,) = address(brl).call(abi.encodeCall(brl.mint, (amount)));
        assert(!ok);
        assert(brl.totalSupply() == supply);
    }

    /// @dev After any mint and any burn within the balance, the supply is exactly the escrow's balance.
    function check_SupplyEqualsEscrowBalance(uint256 minted, uint256 burned) external {
        vm.assume(minted > 0 && minted <= type(uint128).max);
        vm.prank(ESCROW);
        brl.mint(minted);
        vm.assume(burned <= brl.balanceOf(ESCROW));
        vm.prank(ESCROW);
        brl.burn(burned);
        assert(brl.totalSupply() == brl.balanceOf(ESCROW));
    }
}
