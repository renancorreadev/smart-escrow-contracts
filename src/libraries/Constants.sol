// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

/// @title Constantes do Smart Escrow
/// @notice Valores aprovados no catalogo de constantes do LLD (smart-escrow:
/// docs/architecture/solidity/catalogs/constants.md). Backend, signer e scripts de deploy usam os mesmos valores.
/// @dev Os valores DEFAULT_* sao os iniciais passados no deploy; depois sao governados pelo Timelock dentro dos
/// limites. test/unit/base/Constants.t.sol prende cada valor.
library Constants {
    /// @notice Teto da taxa da plataforma, em bps (D69). Igual a taxa inicial.
    uint16 internal constant MAX_FEE_BPS = 100;
    /// @notice Taxa inicial da plataforma, em bps (D65).
    uint16 internal constant DEFAULT_FEE_BPS = 100;
    /// @notice Denominador de bps.
    uint256 internal constant BPS_DENOMINATOR = 10_000;

    /// @notice Casas decimais do BRL (D83).
    uint8 internal constant BRL_DECIMALS = 6;
    /// @notice R$ 0,01 em unidades do BRL: todo valor de pagamento e toda taxa sao multiplos dele (D90).
    uint256 internal constant CENT = 1e4;
    /// @notice Nome e simbolo do token de recibo (D80).
    string internal constant BRL_NAME = "BRL";
    string internal constant BRL_SYMBOL = "BRL";

    /// @notice Prazo de arbitragem a partir da abertura da disputa, descontada a pausa (D54, D94).
    uint64 internal constant ARBITRATION_PERIOD = 24 days;
    /// @notice Janela antes do prazo em que o recebivel nao pode ser cedido (D60).
    uint64 internal constant RECEIVABLE_LOCK_WINDOW = 3 days;

    /// @notice Limites e valor inicial da carencia antes do settle (D133, PROP-32). O inicial e de laboratorio:
    /// compliance confirma antes de producao.
    uint32 internal constant MIN_SETTLEMENT_HOLD = 1 days;
    uint32 internal constant MAX_SETTLEMENT_HOLD = 30 days;
    uint32 internal constant DEFAULT_SETTLEMENT_HOLD = 5 days;

    /// @notice Atraso do Timelock para governanca (D8, D41).
    uint256 internal constant GOVERNANCE_DELAY = 48 hours;

    /// @notice Dominio EIP-712 da factory (voucher e aceite do vendedor).
    string internal constant EIP712_NAME = "SmartEscrowFactory";
    string internal constant EIP712_VERSION = "1";
}
