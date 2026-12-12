// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {BrlToken} from "../../src/BrlToken.sol";

/// @title BrlToken harness
/// @notice Exposes the internal ERC-20 transfer route, which no external function of the token reaches, to prove that
/// the `_update` choke point rejects it on its own (defense in depth for I-C14).
contract BrlTokenHarness is BrlToken {
    constructor(address factory) BrlToken(factory) {}

    function exposedTransfer(address from, address to, uint256 value) external {
        _transfer(from, to, value);
    }
}
