// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

/// @title Recebivel do vendedor
/// @notice ERC-721 com `tokenId = uint256(escrowId)`: quem detem o token recebe o pagamento da negociacao (D7).
/// @dev A cessao exige KYC do destino (D26, D104), respeita a trava de disputa, da janela de 3 dias (D60) e da
/// carencia (PROP-38), e e bloqueada pela pausa global (D91). As restricoes ficam no `_update`, antes do callback.
interface IReceivableNFT is IERC721 {
    /// @notice Chamador nao e um escrow registrado (ou nao e o escrow do token).
    error NotEscrow(address caller);
    /// @notice Cessao durante uma trava do escrow.
    error ReceivableLocked(uint256 tokenId);
    /// @notice Destino sem KYC valido.
    error RecipientNotVerified(address to);

    /// @notice Emite o recebivel da negociacao do escrow chamador para `seller`.
    /// @dev So escrow registrado; `tokenId = uint256(IEscrow(msg.sender).escrowId())`.
    /// @param seller Vendedor da negociacao.
    /// @return tokenId Id do recebivel.
    function mint(address seller) external returns (uint256 tokenId);

    /// @notice Queima o recebivel do escrow chamador.
    /// @dev So o escrow dono do token.
    function burn() external;

    /// @notice Escrow da negociacao de `tokenId` (zero se nao existir).
    /// @param tokenId Id do recebivel.
    /// @return escrow Endereco do escrow.
    function escrowOf(uint256 tokenId) external view returns (address escrow);
}
