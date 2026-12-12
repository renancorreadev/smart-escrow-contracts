// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {AssetStandard, Voucher, VoucherStatus} from "../types/EscrowTypes.sol";

/// @title Factory de negociacoes
/// @notice Valida o voucher EIP-712 e o aceite do vendedor, cria cada negociacao como BeaconProxy por CREATE2 no
/// grupo ativo e guarda a configuracao global: taxa, carencia, allowlist de ativos e pausa (D24, D25, D68, D74, D122).
/// @dev Nasce pausada ate a verificacao do deploy (D118). Governanca pelo Timelock; pausa pelo Safe sem atraso.
interface IEscrowFactory {
    /// @notice Negociacao criada.
    event EscrowCreated(
        bytes32 indexed escrowId,
        address indexed escrow,
        address indexed buyer,
        address seller,
        address arbiter,
        bytes32 termsCommitment,
        uint16 feeBps,
        uint64 deadline,
        uint32 groupId,
        uint32 settlementHold
    );
    /// @notice Grupo de implementacao criado, com o proprio beacon (D122).
    event GroupCreated(uint32 indexed groupId, address beacon, address implementation);
    /// @notice Grupo em que as proximas negociacoes nascem.
    event ActiveGroupChanged(uint32 oldGroupId, uint32 newGroupId);
    /// @notice Carencia das proximas negociacoes (D133).
    event SettlementHoldUpdated(uint32 oldHold, uint32 newHold);
    /// @notice Voucher de negociacao cancelada off-chain (D66).
    event VoucherRevoked(bytes32 indexed escrowId);
    /// @notice Taxa das proximas negociacoes (D64).
    event FeeUpdated(uint16 oldFeeBps, uint16 newFeeBps);
    /// @notice Ativo de entrega incluido ou retirado da allowlist (D47).
    event DeliveryAssetUpdated(address indexed asset, AssetStandard standard, bool allowed);

    /// @notice `msg.sender` nao e o comprador do voucher (D46).
    error NotBuyer(address caller);
    /// @notice Voucher fora da validade.
    error VoucherExpired(uint64 voucherDeadline);
    /// @notice Voucher ja usado.
    error VoucherAlreadyUsed(bytes32 escrowId);
    /// @notice Voucher revogado.
    error VoucherIsRevoked(bytes32 escrowId);
    /// @notice A assinatura nao recupera um TERMS_APPROVER.
    error InvalidApproverSignature();
    /// @notice Aceite do vendedor invalido (ERC-1271; D74, D90).
    error InvalidSellerSignature();
    /// @notice Arbitro sem o papel ARBITER (D56).
    error ArbiterNotAuthorized(address arbiter);
    /// @notice Comprador ou vendedor sem KYC valido.
    error PartyNotVerified(address party);
    /// @notice Endereco zero, comprador igual ao vendedor ou arbitro que e parte (D95).
    error InvalidParties();
    /// @notice Ativo de entrega fora da allowlist (D47).
    error DeliveryAssetNotAllowed(address asset);
    /// @notice Valor zero ou fora do multiplo de CENT (D90).
    error InvalidAmount(uint256 amount);
    /// @notice Prazo no passado ou antes da validade do voucher (D95).
    error InvalidDeadline(uint64 deadline);
    /// @notice Taxa acima de MAX_FEE_BPS (D69).
    error FeeAboveMax(uint16 feeBps);
    /// @notice Ativo nulo, igual ao BrlToken ou sem codigo (D102).
    error InvalidAsset(address asset);
    /// @notice Padrao diferente de ERC20 e ERC721 (D63).
    error InvalidStandard(AssetStandard standard);
    /// @notice Voucher de um grupo que nao e o ativo (D122, PROP-33).
    error GroupNotActive(uint32 groupId, uint32 activeGroupId);
    /// @notice Grupo sem beacon.
    error UnknownGroup(uint32 groupId);
    /// @notice Troca para o grupo que ja e o ativo.
    error GroupAlreadyActive(uint32 groupId);
    /// @notice Implementacao sem codigo ou de outra factory (PROP-36).
    error InvalidImplementation(address implementation);
    /// @notice Carencia fora de [MIN_SETTLEMENT_HOLD, MAX_SETTLEMENT_HOLD] (PROP-32).
    error InvalidSettlementHold(uint32 hold);

    /// @notice Cria a negociacao do voucher `v` como BeaconProxy por CREATE2 e a inicializa na mesma transacao.
    /// @dev Chamada pelo comprador; bloqueada pela pausa. Marca o voucher como usado e emite o recebivel ao vendedor.
    /// @param v Voucher da negociacao.
    /// @param approverSig Assinatura EIP-712 do voucher por um TERMS_APPROVER.
    /// @param sellerSig Aceite EIP-712 do vendedor (SellerAcceptance), verificado por ERC-1271.
    /// @return escrow Endereco da negociacao, igual a `predictEscrowAddress(v.escrowId, v.groupId)`.
    function createEscrow(Voucher calldata v, bytes calldata approverSig, bytes calldata sellerSig)
        external
        returns (address escrow);

    /// @notice Revoga um voucher ainda nao usado (D66).
    /// @dev Papel TERMS_APPROVER; liberada durante a pausa.
    /// @param escrowId Id da negociacao do voucher.
    function revokeVoucher(bytes32 escrowId) external;

    /// @notice Pausa global do sistema (D41, D68).
    /// @dev Papel PAUSER (Safe), sem atraso.
    function pause() external;

    /// @notice Retira a pausa global e soma o tempo pausado em `totalPausedDuration` (D94).
    /// @dev So o Timelock.
    function unpause() external;

    /// @notice Taxa das proximas negociacoes; as abertas mantem a fotografada (D64).
    /// @dev So o Timelock; `newFeeBps <= MAX_FEE_BPS`.
    /// @param newFeeBps Nova taxa em bps.
    function setFeeBps(uint16 newFeeBps) external;

    /// @notice Inclui ou retira um ativo de entrega da allowlist (D47, D63).
    /// @dev So o Timelock.
    /// @param asset Contrato do ativo.
    /// @param standard ERC20 ou ERC721.
    /// @param allowed Verdadeiro para incluir.
    function setDeliveryAssetAllowed(address asset, AssetStandard standard, bool allowed) external;

    /// @notice Cria um grupo de implementacao com um beacon novo, cujo dono e o Timelock (D122, PROP-36).
    /// @dev So o Timelock.
    /// @param implementation Implementacao do Escrow desta factory.
    /// @return groupId Id do grupo criado.
    function createGroup(address implementation) external returns (uint32 groupId);

    /// @notice Define o grupo em que as proximas negociacoes nascem (D122).
    /// @dev So o Timelock.
    /// @param groupId Grupo existente e diferente do ativo.
    function setActiveGroup(uint32 groupId) external;

    /// @notice Carencia das proximas negociacoes (D133).
    /// @dev So o Timelock; dentro de [MIN_SETTLEMENT_HOLD, MAX_SETTLEMENT_HOLD].
    /// @param newHold Nova carencia em segundos.
    function setSettlementHold(uint32 newHold) external;

    /// @notice Endereco que a negociacao `escrowId` tera no grupo `groupId` (o mesmo calculo do signer e do indexer).
    /// @param escrowId Id da negociacao (salt do CREATE2).
    /// @param groupId Grupo de implementacao.
    /// @return escrow Endereco previsto.
    function predictEscrowAddress(bytes32 escrowId, uint32 groupId) external view returns (address escrow);

    /// @notice Se `account` e uma negociacao criada por esta factory.
    /// @param account Endereco consultado.
    /// @return registered Verdadeiro se `groupOf(account) != 0`.
    function isEscrow(address account) external view returns (bool registered);

    /// @notice Grupo da negociacao `escrow` (zero se nao for negociacao desta factory).
    function groupOf(address escrow) external view returns (uint32 groupId);

    /// @notice Beacon do grupo `groupId` (zero se nao existir).
    function beaconOf(uint32 groupId) external view returns (address beacon);

    /// @notice Quantidade de grupos criados.
    function groupCount() external view returns (uint32 count);

    /// @notice Grupo em que as proximas negociacoes nascem.
    function activeGroupId() external view returns (uint32 groupId);

    /// @notice Carencia, em segundos, das proximas negociacoes.
    function settlementHold() external view returns (uint32 hold);

    /// @notice Taxa, em bps, das proximas negociacoes.
    function feeBps() external view returns (uint16 fee);

    /// @notice Teto da taxa, em bps (D69).
    function MAX_FEE_BPS() external view returns (uint16 maxFee);

    /// @notice Padrao com que `asset` esta na allowlist (None se nao estiver).
    function deliveryAssets(address asset) external view returns (AssetStandard standard);

    /// @notice Situacao do voucher da negociacao `escrowId`.
    function voucherStatus(bytes32 escrowId) external view returns (VoucherStatus status);

    /// @notice Digest EIP-712 do voucher, o mesmo que o signer assina.
    /// @param v Voucher.
    /// @return digest Hash tipado do voucher no dominio desta factory.
    function hashVoucher(Voucher calldata v) external view returns (bytes32 digest);

    /// @notice Se o sistema esta pausado (D68). Consultado por todas as negociacoes e satelites.
    function paused() external view returns (bool isPaused);

    /// @notice Tempo total, em segundos, em que o sistema ficou pausado, incluindo a pausa em curso (D94).
    /// @dev O prazo de arbitragem desconta esse tempo; a carencia nao.
    function totalPausedDuration() external view returns (uint64 duration);
}
