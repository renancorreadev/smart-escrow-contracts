// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @title Token de recibo BRL
/// @notice Representa 1:1 os reais congelados na conta bolsao para cada negociacao (D75, D76, D80, D83). So circula
/// entre o escrow e o vazio: um escrow registrado emite para si e queima do proprio saldo.
/// @dev `transfer`, `transferFrom` e `approve` sempre revertem com `TransferDisabled`. Sem ERC20Permit.
/// @custom:security O lastro esta fora da chain (saldo congelado no banco). O contrato garante que so um escrow
/// registrado emite, e o fundPayment exige o papel BRL_MINTER; a conciliacao off-chain confere totalSupply contra
/// os reais congelados (I-O13).
interface IBrlToken is IERC20 {
    /// @notice Toda tentativa de transferencia ou aprovacao.
    error TransferDisabled();
    /// @notice Chamador nao e um escrow registrado na factory.
    error NotEscrow(address caller);
    /// @notice Emissao de zero.
    error InvalidAmount(uint256 amount);

    /// @notice Emite `amount` para o proprio escrow chamador.
    /// @dev So escrow registrado (`factory.isEscrow(msg.sender)`); a pausa e conferida no fundPayment.
    /// @param amount Valor em BRL com 6 casas.
    function mint(uint256 amount) external;

    /// @notice Queima `amount` do saldo do proprio escrow chamador.
    /// @dev So escrow registrado.
    /// @param amount Valor em BRL com 6 casas.
    function burn(uint256 amount) external;
}
