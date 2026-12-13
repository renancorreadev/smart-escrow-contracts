# Catálogo de custom errors

> Status: **PROPOSED**. Erros herdados mantêm a assinatura real da biblioteca, **a conferir na versão fixada do
> OpenZeppelin** (OPEN-01). Nenhum argumento de erro carrega dado pessoal. O mapeamento para o catálogo de erros do
> backend (`docs/blockchain-backend/error-catalog.md`, ainda não criado) será feito na etapa do backend.

## Herdados (OpenZeppelin)

| Erro | Origem | Onde aparece |
| --- | --- | --- |
| `EnforcedPause()` | `PausableUpgradeable` | funções bloqueadas pela pausa (PROP-21) |
| `ExpectedPause()` | `PausableUpgradeable` | `unpause` sem pausa ativa |
| `AccessManagedUnauthorized(address caller)` | `AccessManagedUpgradeable` | funções `restricted` dos contratos fixos |
| `ReentrancyGuardReentrantCall()` | `ReentrancyGuard` | funções com `nonReentrant` |
| `SafeERC20FailedOperation(address token)` | `SafeERC20` | depósito e devolução de ERC-20 |
| `InvalidInitialization()` | `Initializable` | `initialize` repetido ou na implementação |
| `ERC721NonexistentToken(uint256)`, `ERC721InsufficientApproval(address,uint256)` | `ERC721Upgradeable` | rotas do NFT |
| Erros e panics de contratos externos | tokens da allowlist | propagados sem captura |

## EscrowFactory

| Erro | Condição | Função |
| --- | --- | --- |
| `NotBuyer(address caller)` | `msg.sender != v.buyer` (D46) | `createEscrow` |
| `VoucherExpired(uint64 voucherDeadline)` | `block.timestamp >= v.voucherDeadline` | `createEscrow` |
| `VoucherAlreadyUsed(bytes32 escrowId)` | `voucherStatus == Used` | `createEscrow` |
| `VoucherIsRevoked(bytes32 escrowId)` | `voucherStatus == Revoked` | `createEscrow`, `revokeVoucher` |
| `InvalidApproverSignature()` | assinatura não recupera um `TERMS_APPROVER` | `createEscrow` |
| `InvalidSellerSignature()` | aceite do vendedor inválido por ERC-1271 (D74, D90) | `createEscrow` |
| `ArbiterNotAuthorized(address arbiter)` | árbitro sem `ARBITER` (D56) | `createEscrow` |
| `PartyNotVerified(address party)` | comprador ou vendedor sem KYC válido | `createEscrow` |
| `InvalidParties()` | endereço zero, comprador = vendedor, ou árbitro é parte | `createEscrow` |
| `DeliveryAssetNotAllowed(address asset)` | ativo de entrega fora da allowlist (D47) | `createEscrow` |
| `InvalidAmount(uint256 amount)` | zero ou não múltiplo de `CENT` (D90) | `createEscrow` |
| `InvalidDeadline(uint64 deadline)` | prazo no passado ou antes do voucher | `createEscrow` |
| `FeeAboveMax(uint16 feeBps)` | `feeBps > MAX_FEE_BPS` (D69) | `setFeeBps`, `initialize` |
| `InvalidAsset(address asset)` | ativo nulo, igual ao `BrlToken` ou sem código | `setDeliveryAssetAllowed` |
| `InvalidStandard(AssetStandard standard)` | permitir ativo com padrão diferente de ERC-20 e ERC-721 (D63) | `setDeliveryAssetAllowed` |
| `GroupNotActive(uint32 groupId, uint32 activeGroupId)` | voucher de um grupo que não é o ativo (D122, PROP-33) | `createEscrow` |
| `UnknownGroup(uint32 groupId)` | grupo sem beacon | `setActiveGroup` |
| `GroupAlreadyActive(uint32 groupId)` | troca para o grupo que já é o ativo | `setActiveGroup` |
| `InvalidImplementation(address implementation)` | sem código, ou `FACTORY()` diferente desta factory (PROP-36) | `createGroup`, `initialize` |
| `InvalidSettlementHold(uint32 hold)` | fora de `[MIN_SETTLEMENT_HOLD, MAX_SETTLEMENT_HOLD]` (PROP-32) | `setSettlementHold`, `initialize` |
| `InvalidAccount(address account)` | endereço nulo no constructor ou no `accessManager` do `initialize` | `constructor`, `initialize` |
| `UnknownGroup(uint32 groupId)` | também em `predictEscrowAddress` de grupo inexistente | `predictEscrowAddress` |
| `EnforcedPause()`, `ExpectedPause()` (herdados, `PausableUpgradeable`) | criar com o sistema pausado; pausar de novo; despausar sem pausa | `createEscrow`, `pause`, `unpause` |

## Escrow

| Erro | Condição | Funções |
| --- | --- | --- |
| `NotFactory(address caller)` | `initialize` fora da factory | `initialize` |
| `InvalidState(State current)` | estado não permite a função | todas as transições |
| `Unauthorized(address caller)` | chamador sem o papel ou fora das partes permitidas | `fundPayment`, `depositDelivery`, `attest`, `settle`, `openDispute`, `reassignArbiter`, `reversePayment` |
| `RoleHasExecutionDelay(uint64 roleId)` | `hasRole` devolve atraso diferente de zero (D62) | funções com papel |
| `DeadlinePassed(uint64 deadline)` | `block.timestamp >= deadline` | `fundPayment`, `depositDelivery`, `attest` |
| `DeadlineNotReached(uint64 deadline)` | `block.timestamp < deadline` | `refund` em `Active` |
| `AlreadyFulfilled()` | contrapartida já cumprida | `fundPayment`, `depositDelivery`, `attest` |
| `WrongCounterpartKind()` | depositar entrega off-chain ou atestar entrega on-chain | `depositDelivery`, `attest` |
| `AmountMismatch(uint256 declared, uint256 expected)` | `declaredAmount` diferente do valor (D50) | `attest` |
| `BalanceMismatch(uint256 received, uint256 expected)` | saldo recebido diferente do esperado (token com taxa) | `fundPayment`, `depositDelivery` |
| `HolderNotVerified(address holder)` | detentor sem KYC em `releaseHeldPayment` | `releaseHeldPayment` |
| `ArbitrationPeriodOver(uint64 endsAt)` | decisão após 24 dias (D54) | `resolveDispute` |
| `ArbitrationPeriodActive(uint64 endsAt)` | reembolso em disputa antes de 24 dias | `refund` |
| `NotArbiter(address caller)` | chamador não é o árbitro da negociação | `resolveDispute` |
| `ArbiterRevoked(address arbiter)` | árbitro perdeu o papel (D67) | `resolveDispute` |
| `InvalidArbiter(address newArbiter)` | substituto sem `ARBITER`, zero ou parte | `reassignArbiter` |
| `EmptyCommitment()` | compromisso (`pixRefCommitment`, `evidenceCommitment`, `reasonCommitment`, `reversalCommitment`) igual a zero | `fundPayment`, `attest`, `openDispute`, `reversePayment` |
| `DeliveryNotReceived(address asset, uint256 tokenId)` | depois do `transferFrom`, o escrow não é o dono do ERC-721 | `depositDelivery` |
| `PaymentNotFunded()` | decisão pela entrega sem o BRL emitido (D92, PROP-23); reversão sem BRL emitido (D135) | `resolveDispute`, `reversePayment` |
| `SettlementHoldActive(uint64 releaseAt)` | liquidação antes do fim da carência (D133, PROP-31) | `settle`, `resolveDispute(DeliveryFulfilled)` |
| `DeliveryNotDeposited()` | decisão pela entrega com entrega **on-chain** ainda não depositada: não há ativo para entregar ao comprador | `resolveDispute` |
| `NothingToWithdraw()` | nenhuma devolução pendente | `withdrawReturnedDelivery` |
| `EnforcedPause()` | `factory.paused()` verdadeiro; declarado na `IEscrow` com o mesmo seletor do OpenZeppelin | funções bloqueadas pela pausa (D91) |
| `InvalidAccount(address account)` | endereço nulo no constructor | `constructor` |
| `ReentrancyGuardReentrantCall()` (herdado) | token de entrega reentra durante `depositDelivery` ou `settle` | funções com `nonReentrant` |

## BrlToken, ReceivableNFT, IdentityRegistry, AuditAnchor

| Erro | Condição | Funções |
| --- | --- | --- |
| `TransferDisabled()` | qualquer `transfer`, `transferFrom` ou `approve` do BRL (D76) | BrlToken |
| `NotEscrow(address caller)` | chamador não é escrow registrado | `BrlToken.mint`, `burn`; `ReceivableNFT.mint`, `burn` |
| `ReceivableLocked(uint256 tokenId)` | transferência em `Disputed` ou na janela de 3 dias (D60) | `ReceivableNFT` (rotas de transferência) |
| `RecipientNotVerified(address to)` | destino sem KYC (D26, D104) | `ReceivableNFT` (mint e rotas de transferência) |
| `EnforcedPause()` | `FACTORY.paused()` verdadeiro numa cessão; declarado na `IReceivableNFT` com o mesmo seletor do OpenZeppelin | `ReceivableNFT` (rotas de transferência) |
| `InvalidAccount(address account)` | `factory` ou `identityRegistry` nulo no constructor; `accessManager` nulo no `initialize` | `ReceivableNFT` |
| `ERC721InvalidSender(address(0))` (herdado) | segundo `mint` do mesmo `escrowId` | `ReceivableNFT.mint` |
| `InvalidValidUntil(uint64 validUntil)` | validade no passado | `IdentityRegistry.setKyc` |
| `InvalidAccount(address account)` | endereço nulo (também `factory` no constructor e `accessManager` no `initialize`, D162) | `IdentityRegistry.setKyc`, `revokeKyc`, `constructor`, `initialize` |
| `EnforcedPause()` | `FACTORY.paused()` verdadeiro; declarado na `IIdentityRegistry` com o mesmo seletor do OpenZeppelin, porque o registry não herda `Pausable` | `IdentityRegistry.setKyc` |
| `InvalidAmount(uint256 amount)` | `mint` de zero | `BrlToken.mint` |
| `InvalidAccount(address account)` | `factory` nulo no constructor ou `accessManager` nulo no `initialize` | `BrlToken` |
| `ERC20InsufficientBalance(address sender, uint256 balance, uint256 needed)` (herdado) | escrow queima mais do que tem | `BrlToken.burn` |
| `NonSequentialAnchor(uint64 expectedFromSeq, uint64 fromSeq)` | `fromSeq != lastToSeq + 1` (D73) | `AuditAnchor.anchor` |
| `InvalidRange(uint64 fromSeq, uint64 toSeq)` | `toSeq < fromSeq` | `AuditAnchor.anchor` |
| `EmptyRoot()` | `merkleRoot == bytes32(0)` | `AuditAnchor.anchor` |
| `InvalidAccount(address account)` | `accessManager` nulo | `AuditAnchor.initialize` |
| `BatchTooLarge(uint64 size, uint64 maxSize)` | lote com mais de `AUDIT_MAX_BATCH_SIZE` eventos (OPEN-32) | `AuditAnchor.anchor` |

## EscrowPaymaster

| Erro | Condição | Funções |
| --- | --- | --- |
| `NotEntryPoint(address caller)` | chamada fora do `EntryPoint` | `validatePaymasterUserOp`, `postOp` |
| `InvalidPaymasterData()` | `paymasterData` fora do formato | `validatePaymasterUserOp` |
| `CostAboveLimit(uint256 maxCost, uint256 limit)` | custo máximo acima do teto | `validatePaymasterUserOp` |
| (sem erro) assinatura inválida | devolve `sigFailed` em `validationData`, como exige o ERC-4337 | `validatePaymasterUserOp` |
