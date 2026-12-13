// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

/// @title Defective BRL
/// @notice Mints one unit less than asked: stands for a faulty BrlToken upgrade, which the escrow's received-balance
/// check must catch (D100).
contract MockShortMintBrl {
    mapping(address account => uint256 balance) public balanceOf;

    function mint(uint256 amount) external {
        balanceOf[msg.sender] += amount - 1;
    }

    function burn(uint256 amount) external {
        balanceOf[msg.sender] -= amount;
    }
}
