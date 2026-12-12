// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

/// @title Factory de teste
/// @notice Implementa so o que os satelites (BrlToken, ReceivableNFT, IdentityRegistry) leem da factory: registro de
/// escrows, pausa global e tempo pausado. Permite testar os satelites antes do nucleo (M1 e M2).
/// @dev Os seletores sao os mesmos da IEscrowFactory: o satelite chama esta factory pela interface real.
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
