// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

/// @title Negociacao de teste
/// @notice Implementa so o que o ReceivableNFT le do escrow: o id da negociacao e a trava de cessao (D60, PROP-38).
/// @dev Os testes fazem `vm.prank(address(mockEscrow))` para chamar os satelites como se fossem a negociacao.
contract MockEscrow {
    bytes32 public escrowId;
    bool public isReceivableTransferLocked;

    constructor(bytes32 id) {
        escrowId = id;
    }

    function setReceivableTransferLocked(bool locked) external {
        isReceivableTransferLocked = locked;
    }
}
