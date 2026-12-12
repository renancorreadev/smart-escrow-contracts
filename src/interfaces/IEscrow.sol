// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Counterpart, Outcome, RefundReason, State, Voucher} from "../types/EscrowTypes.sol";

/// @title Negociacao
/// @notice Uma negociacao entre comprador e vendedor: custodia as contrapartidas on-chain, recebe a emissao do BRL,
/// liquida em DvP com queima do BRL e trata disputa, reversao e reembolso (D20, D25, D51, D77, D133, D135).
/// @dev Implementacao atras do beacon do grupo; uma instancia BeaconProxy por negociacao. Os eventos sao emitidos
/// pelo endereco do proxy, que o indexer confere contra o CREATE2.
interface IEscrow {
    /// @notice BRL emitido no escrow depois do Pix conciliado (D81).
    event PaymentFunded(bytes32 indexed escrowId, uint256 amount, bytes32 pixRefCommitment);
    /// @notice Entrega on-chain depositada pelo vendedor.
    event DeliveryDeposited(bytes32 indexed escrowId, address asset, uint256 amountOrId);
    /// @notice Entrega off-chain atestada (D40, D50).
    event CounterpartAttested(bytes32 indexed escrowId, bytes32 evidenceCommitment, uint256 declaredAmount);
    /// @notice As duas contrapartidas foram cumpridas.
    event EscrowReady(bytes32 indexed escrowId);
    /// @notice Liquidada: o banco paga `netAmount` por Pix ao detentor (D77).
    event Settled(bytes32 indexed escrowId, address indexed holder, uint256 netAmount, uint256 fee);
    /// @notice Liquidada com o pagamento retido: detentor sem KYC (D44, D98).
    event PaymentHeld(bytes32 indexed escrowId, address indexed holder, uint256 netAmount, uint256 fee);
    /// @notice Pagamento retido liberado ao detentor (D73).
    event HeldPaymentReleased(bytes32 indexed escrowId, address indexed holder, uint256 netAmount);
    /// @notice Disputa aberta por uma das partes.
    event DisputeOpened(bytes32 indexed escrowId, address indexed openedBy, bytes32 reasonCommitment);
    /// @notice Disputa decidida pelo arbitro.
    event DisputeResolved(bytes32 indexed escrowId, address indexed arbiter, Outcome outcome);
    /// @notice Arbitro substituido pelo Timelock (D71).
    event ArbiterReassigned(bytes32 indexed escrowId, address oldArbiter, address newArbiter);
    /// @notice Reembolsada: o banco devolve o Pix ao comprador (D51, D54, D135).
    event Refunded(bytes32 indexed escrowId, address indexed buyer, uint256 paymentAmount, RefundReason reason);
    /// @notice Entrega devolvida ao vendedor (D99, D105).
    event DeliveryReturnWithdrawn(bytes32 indexed escrowId, address indexed seller, address asset, uint256 amountOrId);
    /// @notice Pagamento revertido por MED, antes do Refunded (D135). O SOC alerta em todo evento (T53).
    event PaymentReversed(bytes32 indexed escrowId, bytes32 reversalCommitment);

    /// @notice `initialize` fora da factory.
    error NotFactory(address caller);
    /// @notice O estado atual nao permite a funcao.
    error InvalidState(State current);
    /// @notice Chamador sem o papel ou fora das partes permitidas.
    error Unauthorized(address caller);
    /// @notice O papel tem atraso de execucao diferente de zero (D62).
    error RoleHasExecutionDelay(uint64 roleId);
    /// @notice Acao a partir do prazo.
    error DeadlinePassed(uint64 deadline);
    /// @notice Reembolso em Active antes do prazo.
    error DeadlineNotReached(uint64 deadline);
    /// @notice Contrapartida ja cumprida.
    error AlreadyFulfilled();
    /// @notice Deposito de entrega off-chain ou atestacao de entrega on-chain.
    error WrongCounterpartKind();
    /// @notice Valor declarado na atestacao diferente do valor da entrega (D50).
    error AmountMismatch(uint256 declared, uint256 expected);
    /// @notice Saldo recebido diferente do esperado (token com taxa na transferencia).
    error BalanceMismatch(uint256 received, uint256 expected);
    /// @notice Detentor sem KYC ao liberar o pagamento retido.
    error HolderNotVerified(address holder);
    /// @notice Decisao depois do prazo de arbitragem (D54).
    error ArbitrationPeriodOver(uint64 endsAt);
    /// @notice Reembolso de disputa antes do prazo de arbitragem.
    error ArbitrationPeriodActive(uint64 endsAt);
    /// @notice Chamador nao e o arbitro da negociacao.
    error NotArbiter(address caller);
    /// @notice O arbitro perdeu o papel ARBITER (D67).
    error ArbiterRevoked(address arbiter);
    /// @notice Substituto sem ARBITER, zero ou parte.
    error InvalidArbiter(address newArbiter);
    /// @notice Compromisso igual a zero.
    error EmptyCommitment();
    /// @notice Depois do transferFrom, o escrow nao e o dono do ERC-721.
    error DeliveryNotReceived(address asset, uint256 tokenId);
    /// @notice Decisao pela entrega ou reversao sem o BRL emitido (D92, D135).
    error PaymentNotFunded();
    /// @notice Liquidacao antes do fim da carencia (D133, PROP-31).
    error SettlementHoldActive(uint64 releaseAt);
    /// @notice Decisao pela entrega com a entrega on-chain ainda nao depositada.
    error DeliveryNotDeposited();
    /// @notice Nenhuma devolucao pendente.
    error NothingToWithdraw();

    /// @notice Inicializa a negociacao a partir do voucher, com a taxa e a carencia fotografadas (D64, D133).
    /// @dev So a factory, na mesma transacao do CREATE2.
    /// @param v Voucher validado pela factory.
    /// @param feeBpsSnapshot Taxa vigente na factory.
    /// @param settlementHoldSnapshot Carencia vigente na factory.
    function initialize(Voucher calldata v, uint16 feeBpsSnapshot, uint32 settlementHoldSnapshot) external;

    /// @notice Emite o BRL do pagamento no escrow depois do Pix conciliado (D78, D81).
    /// @dev Papel BRL_MINTER com atraso zero; estado Active; bloqueada pela pausa.
    /// @param pixRefCommitment Compromisso HMAC da referencia do Pix.
    function fundPayment(bytes32 pixRefCommitment) external;

    /// @notice Deposita a entrega on-chain (PROP-16).
    /// @dev So o vendedor; estado Active; bloqueada pela pausa.
    function depositDelivery() external;

    /// @notice Atesta a entrega off-chain (D40, D50).
    /// @dev Papel ATTESTOR com atraso zero; estado Active; bloqueada pela pausa.
    /// @param evidenceCommitment Compromisso HMAC da evidencia.
    /// @param declaredAmount Valor declarado, igual ao da entrega.
    function attest(bytes32 evidenceCommitment, uint256 declaredAmount) external;

    /// @notice Liquida em DvP depois da carencia: queima o BRL e entrega o ativo ao comprador (D53, D133).
    /// @dev SETTLER, comprador, vendedor ou detentor do recebivel; estado Ready; bloqueada pela pausa.
    function settle() external;

    /// @notice Reverte o pagamento por MED e reembolsa (D135).
    /// @dev Papel PAYMENT_REVERSER com atraso zero; Active, Ready ou Disputed com pagamento; bloqueada pela pausa.
    /// @param reversalCommitment Compromisso HMAC da ordem de reversao do banco.
    function reversePayment(bytes32 reversalCommitment) external;

    /// @notice Libera o pagamento retido quando o detentor tem KYC (D73).
    /// @dev Qualquer conta; estado PaymentHeld; bloqueada pela pausa.
    function releaseHeldPayment() external;

    /// @notice Abre disputa (D14).
    /// @dev Comprador ou vendedor; Active (antes do prazo) ou Ready; bloqueada pela pausa.
    /// @param reasonCommitment Compromisso HMAC do motivo.
    function openDispute(bytes32 reasonCommitment) external;

    /// @notice Decide a disputa (D54, D67).
    /// @dev O arbitro da negociacao, com ARBITER; estado Disputed; dentro do prazo de arbitragem.
    /// @param outcome Entrega cumprida ou reembolso.
    function resolveDispute(Outcome outcome) external;

    /// @notice Substitui o arbitro sem reiniciar o prazo (D71).
    /// @dev So o Timelock; estado Disputed; liberada durante a pausa.
    /// @param newArbiter Novo arbitro, com ARBITER e fora das partes.
    function reassignArbiter(address newArbiter) external;

    /// @notice Reembolsa depois do prazo (Active) ou do prazo de arbitragem (Disputed) (D51, D54).
    /// @dev Qualquer conta; liberada durante a pausa (D55).
    function refund() external;

    /// @notice Devolve ao vendedor a entrega on-chain de uma negociacao reembolsada (D99, D105).
    /// @dev So o vendedor; liberada durante a pausa.
    function withdrawReturnedDelivery() external;

    /// @notice Factory que criou a negociacao (imutavel na implementacao; conferida em createGroup, PROP-36).
    function FACTORY() external view returns (address factory);

    /// @notice Versao da implementacao (PROP-37).
    function VERSION() external view returns (uint16 version);

    /// @notice Estado atual.
    function state() external view returns (State current);

    /// @notice Id da negociacao.
    function escrowId() external view returns (bytes32 id);

    /// @notice Partes e arbitro.
    function parties() external view returns (address buyer, address seller, address arbiter);

    /// @notice Compromisso HMAC dos termos (D43).
    function termsCommitment() external view returns (bytes32 commitment);

    /// @notice Contrapartida de pagamento (BRL).
    function payment() external view returns (Counterpart memory counterpart);

    /// @notice Contrapartida de entrega.
    function delivery() external view returns (Counterpart memory counterpart);

    /// @notice Prazo para cumprir as contrapartidas.
    function deadline() external view returns (uint64 timestamp);

    /// @notice Taxa fotografada na criacao, em bps (D64).
    function feeBps() external view returns (uint16 fee);

    /// @notice Carencia fotografada na criacao, em segundos (D133).
    function settlementHold() external view returns (uint32 hold);

    /// @notice Momento da emissao do BRL (zero antes dela).
    function paymentFundedAt() external view returns (uint64 timestamp);

    /// @notice Momento a partir do qual o settle e permitido (zero se o BRL nao foi emitido).
    function settlementReleaseAt() external view returns (uint64 timestamp);

    /// @notice Dados da disputa (zeros se nao houve).
    function dispute() external view returns (uint64 openedAt, address openedBy, bytes32 reasonCommitment);

    /// @notice Fim do prazo de arbitragem, descontado o tempo pausado (D94). Zero sem disputa.
    function arbitrationEndsAt() external view returns (uint64 timestamp);

    /// @notice Se ha entrega on-chain esperando a retirada pelo vendedor (D99).
    function deliveryReturnPending() external view returns (bool pending);

    /// @notice Se o recebivel nao pode ser cedido agora: disputa, janela de 3 dias ou carencia (D60, PROP-38).
    function isReceivableTransferLocked() external view returns (bool locked);
}
