// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";

/// @title Test ERC-20 delivery asset
/// @notice Plain ERC-20 with open minting, for allowlist and delivery tests.
contract MockDeliveryToken is ERC20 {
    constructor() ERC20("Delivery Token", "DLT") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

/// @title Test ERC-721 delivery asset
/// @notice Plain ERC-721 with open minting, for allowlist and delivery tests.
contract MockDeliveryNft is ERC721 {
    constructor() ERC721("Delivery NFT", "DLN") {}

    function mint(address to, uint256 tokenId) external {
        _mint(to, tokenId);
    }
}
