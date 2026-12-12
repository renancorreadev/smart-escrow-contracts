// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

/// @title Ancora da trilha de auditoria
/// @notice Guarda em sequencia, sem lacunas, as raizes Merkle dos registros de auditoria off-chain (D28, D73, D104).
/// @dev O AuditVerifier recalcula a raiz de uma faixa e compara com `rootOf(toSeq)`.
interface IAuditAnchor {
    /// @notice Faixa [`fromSeq`, `toSeq`] ancorada com a raiz `merkleRoot`.
    event Anchored(uint64 indexed fromSeq, uint64 indexed toSeq, bytes32 merkleRoot);

    /// @notice A faixa nao comeca logo depois da ultima ancorada.
    error NonSequentialAnchor(uint64 expectedFromSeq, uint64 fromSeq);
    /// @notice `toSeq` menor que `fromSeq`.
    error InvalidRange(uint64 fromSeq, uint64 toSeq);
    /// @notice Raiz igual a zero.
    error EmptyRoot();

    /// @notice Ancora a raiz da faixa [`fromSeq`, `toSeq`].
    /// @dev Papel AUDIT_ANCHOR; liberada durante a pausa. Exige `fromSeq == lastToSeq() + 1`.
    /// @param merkleRoot Raiz Merkle dos registros da faixa.
    /// @param fromSeq Primeiro numero de sequencia da faixa.
    /// @param toSeq Ultimo numero de sequencia da faixa.
    function anchor(bytes32 merkleRoot, uint64 fromSeq, uint64 toSeq) external;

    /// @notice Ultimo numero de sequencia ancorado (zero antes da primeira ancora).
    /// @return seq Ultimo `toSeq`.
    function lastToSeq() external view returns (uint64 seq);

    /// @notice Raiz da faixa que termina em `toSeq` (zero se nao existir).
    /// @param toSeq Ultimo numero de sequencia da faixa.
    /// @return root Raiz Merkle.
    function rootOf(uint64 toSeq) external view returns (bytes32 root);
}
