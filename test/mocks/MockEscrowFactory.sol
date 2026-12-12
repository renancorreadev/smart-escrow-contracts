// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

/// @title Test factory
/// @notice Implements only what the satellite contracts (BrlToken, ReceivableNFT, IdentityRegistry) read from the
/// factory: the escrow registry, the global pause and the paused time. Lets the satellites be tested before the core
/// (M1 and M2).
/// @dev Selectors match IEscrowFactory: a satellite calls this mock through the real interface.
contract MockEscrowFactory {
    mapping(address account => bool registered) public isEscrow;
    bool public paused;
    uint64 public totalPausedDuration;

    function setEscrow(address account, bool registered) external {
        isEscrow[account] = registered;
    }

    function setPaused(bool isPaused) external {
        paused = isPaused;
    }

    function setTotalPausedDuration(uint64 duration) external {
        totalPausedDuration = duration;
    }
}
