// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

/// @title Registro de KYC on-chain
/// @notice Status de KYC por endereco, sem nenhum dado pessoal: so a validade (D26, D43, D72).
/// @dev Lido pela factory (partes), pelo escrow (detentor no settle) e pelo recebivel (destino de cada cessao).
interface IIdentityRegistry {
    /// @notice KYC registrado ou renovado ate `validUntil`.
    event KycSet(address indexed account, uint64 validUntil);
    /// @notice KYC revogado antes da validade.
    event KycRevoked(address indexed account);

    /// @notice Validade no passado (ou agora).
    error InvalidValidUntil(uint64 validUntil);
    /// @notice Endereco nulo.
    error InvalidAccount(address account);

    /// @notice Registra ou renova o KYC de `account` ate `expiry`.
    /// @dev Papel KYC_REGISTRAR; bloqueada pela pausa global.
    /// @param account Conta (smart account da parte).
    /// @param expiry Timestamp em que o KYC deixa de valer.
    function setKyc(address account, uint64 expiry) external;

    /// @notice Revoga o KYC de `account` imediatamente.
    /// @dev Papel KYC_REGISTRAR; liberada durante a pausa (D91): revogar sempre precisa funcionar.
    /// @param account Conta a revogar.
    function revokeKyc(address account) external;

    /// @notice Se `account` tem KYC valido agora. Expira sozinho, sem transacao (D104).
    /// @param account Conta consultada.
    /// @return verified Verdadeiro enquanto `block.timestamp < validUntil(account)`.
    function isVerified(address account) external view returns (bool verified);

    /// @notice Validade do KYC de `account` (zero se nunca registrado ou revogado).
    /// @param account Conta consultada.
    /// @return expiry Timestamp em que o KYC deixa de valer.
    function validUntil(address account) external view returns (uint64 expiry);
}
