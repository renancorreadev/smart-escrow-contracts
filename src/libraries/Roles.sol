// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

/// @title Papeis do AccessManager
/// @notice Ids dos papeis do Smart Escrow (catalogo de constantes do LLD, smart-escrow:
/// docs/architecture/solidity/catalogs/constants.md). Os ids sao arbitrarios; o que importa e que contratos,
/// backend, signer e scripts de deploy usem a mesma tabela. Mudar um id quebra todos eles.
/// @dev test/unit/base/Roles.t.sol prende cada id e confere que sao unicos.
library Roles {
    /// @notice Administrador do AccessManager: o Timelock. Igual ao ADMIN_ROLE do OpenZeppelin.
    uint64 internal constant ADMIN_ROLE = 0;
    /// @notice Emite o BRL no escrow depois do Pix conciliado (Escrow.fundPayment; D78, D81).
    uint64 internal constant BRL_MINTER = 1;
    /// @notice Atesta a entrega off-chain (Escrow.attest; D40, D50).
    uint64 internal constant ATTESTOR = 2;
    /// @notice Liquida pela plataforma, alternativa as partes (Escrow.settle; D53).
    uint64 internal constant SETTLER = 3;
    /// @notice Assina vouchers e os revoga (EscrowFactory.createEscrow, revokeVoucher; D24, D66).
    uint64 internal constant TERMS_APPROVER = 4;
    /// @notice Registra e revoga KYC (IdentityRegistry.setKyc, revokeKyc).
    uint64 internal constant KYC_REGISTRAR = 5;
    /// @notice Ancora as raizes da auditoria (AuditAnchor.anchor; D28).
    uint64 internal constant AUDIT_ANCHOR = 6;
    /// @notice Arbitros aprovados (EscrowFactory.createEscrow, Escrow.resolveDispute; D56, D67).
    uint64 internal constant ARBITER = 7;
    /// @notice Pausa emergencial pelo Safe, sem atraso (EscrowFactory.pause; D41, D68).
    uint64 internal constant PAUSER = 8;
    /// @notice Cancela operacoes agendadas no AccessManager (Safe; D41).
    uint64 internal constant GUARDIAN = 9;
    /// @notice Admin dos papeis operacionais 1 a 7 e 11 (Safe; D101).
    uint64 internal constant ROLE_ADMIN_SAFE = 10;
    /// @notice Reverte o pagamento por MED (Escrow.reversePayment; D135).
    uint64 internal constant PAYMENT_REVERSER = 11;

    /// @notice Atraso de concessao dos papeis operacionais (1 a 7 e 11): o papel so vale depois dele (D101).
    uint32 internal constant OPERATIONAL_GRANT_DELAY = 48 hours;
}
