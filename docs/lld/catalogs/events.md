# Catálogo de eventos

> Status: **PROPOSED**. O **emissor real** de eventos do `Escrow` é o endereço do `BeaconProxy` da negociação, e não
> o da implementação: o indexer confere esse endereço contra o CREATE2 calculado (D25). Nenhum campo carrega dado
> pessoal; termos, evidências e motivos vão como compromisso HMAC (D43).

## EscrowFactory

| Assinatura | Emissor | `indexed` | Quando | Consumidor off-chain |
| --- | --- | --- | --- | --- |
| `EscrowCreated(bytes32 indexed escrowId, address indexed escrow, address indexed buyer, address seller, address arbiter, bytes32 termsCommitment, uint16 feeBps, uint64 deadline, uint32 groupId, uint32 settlementHold)` | proxy da factory | escrowId, escrow, buyer | fim de `createEscrow` | indexer: `known_escrows` (CREATE2 com o beacon do `groupId`); API: `CREATED` |
| `GroupCreated(uint32 indexed groupId, address beacon, address implementation)` | proxy da factory | groupId | `initialize` (grupo 1), `createGroup` | indexer: beacons conhecidos; SOC |
| `ActiveGroupChanged(uint32 oldGroupId, uint32 newGroupId)` | proxy da factory | — | `setActiveGroup` | API: `groupId` dos próximos vouchers; SOC |
| `SettlementHoldUpdated(uint32 oldHold, uint32 newHold)` | proxy da factory | — | `setSettlementHold` | API: carência das próximas negociações |
| `VoucherRevoked(bytes32 indexed escrowId)` | proxy da factory | escrowId | `revokeVoucher` | API: confirma o cancelamento (D66) |
| `FeeUpdated(uint16 oldFeeBps, uint16 newFeeBps)` | proxy da factory | — | `setFeeBps` | API: taxa das próximas negociações |
| `DeliveryAssetUpdated(address indexed asset, AssetStandard standard, bool allowed)` | proxy da factory | asset | `setDeliveryAssetAllowed` | API: ativos aceitos |
| `Paused(address account)`, `Unpaused(address account)` (herdados) | proxy da factory | — | `pause`, `unpause` | API e SOC: modo de incidente |
| `Upgraded(address indexed implementation)` (herdado, ERC-1967) | proxy | implementation | upgrade | SOC: alerta |

## Escrow (emitido pelo BeaconProxy da negociação)

| Assinatura | `indexed` | Quando | Consumidor off-chain |
| --- | --- | --- | --- |
| `PaymentFunded(bytes32 indexed escrowId, uint256 amount, bytes32 pixRefCommitment)` | escrowId | `fundPayment` | API: contrapartida de pagamento cumprida; auditoria |
| `DeliveryDeposited(bytes32 indexed escrowId, address asset, uint256 amountOrId)` | escrowId | `depositDelivery` | API: contrapartida de entrega cumprida |
| `CounterpartAttested(bytes32 indexed escrowId, bytes32 evidenceCommitment, uint256 declaredAmount)` | escrowId | `attest` | API: atestação `ATTESTED` |
| `EscrowReady(bytes32 indexed escrowId)` | escrowId | quando a segunda contrapartida é cumprida | API: `READY`; disparo do `settle` pelo `SETTLER` |
| `Settled(bytes32 indexed escrowId, address indexed holder, uint256 netAmount, uint256 fee)` | escrowId, holder | `settle` ou `resolveDispute` com KYC válido | **payout:** Pix de `netAmount` ao detentor (D77, I-O14) |
| `PaymentHeld(bytes32 indexed escrowId, address indexed holder, uint256 netAmount, uint256 fee)` | escrowId, holder | `settle` ou `resolveDispute` sem KYC do detentor | API: `PAYMENT_HELD`; aviso ao detentor |
| `HeldPaymentReleased(bytes32 indexed escrowId, address indexed holder, uint256 netAmount)` | escrowId, holder | `releaseHeldPayment` | **payout:** Pix ao detentor |
| `DisputeOpened(bytes32 indexed escrowId, address indexed openedBy, bytes32 reasonCommitment)` | escrowId, openedBy | `openDispute` | API: `DISPUTED`; fila do árbitro |
| `DisputeResolved(bytes32 indexed escrowId, address indexed arbiter, Outcome outcome)` | escrowId, arbiter | `resolveDispute` | API e auditoria |
| `ArbiterReassigned(bytes32 indexed escrowId, address oldArbiter, address newArbiter)` | escrowId | `reassignArbiter` | API e SOC |
| `Refunded(bytes32 indexed escrowId, address indexed buyer, uint256 paymentAmount, RefundReason reason)` | escrowId, buyer | `refund` ou `resolveDispute(Refund)` | **payout:** Pix de volta ao comprador; aviso ao vendedor de devolução pendente (D99) |
| `DeliveryReturnWithdrawn(bytes32 indexed escrowId, address indexed seller, address asset, uint256 amountOrId)` | escrowId, seller | `withdrawReturnedDelivery` | API: devolução concluída |
| `PaymentReversed(bytes32 indexed escrowId, bytes32 reversalCommitment)` | escrowId | `reversePayment`, antes do `Refunded` | **SOC: alerta em todo evento** (T53); auditoria; o banco conclui a devolução pelo MED |
| `Upgraded(address indexed implementation)` (herdado, emitido pelo `UpgradeableBeacon` de cada grupo) | implementation | upgrade de um grupo | SOC: alerta; indexer: `VERSION()` da nova implementação |

`RefundReason`: `DeadlinePassed`, `ArbiterDecision`, `ArbitrationExpired` e `PaymentReversed` (D135). Em todos, o
Pix de volta vai à conta de origem do Pix de entrada.

## BrlToken, ReceivableNFT, IdentityRegistry, AuditAnchor

| Assinatura | Emissor | Quando | Consumidor off-chain |
| --- | --- | --- | --- |
| `Transfer(address indexed from, address indexed to, uint256 value)` (herdado, ERC-20) | BrlToken | `mint` (`from = 0`) e `burn` (`to = 0`) | conciliação: `totalSupply` × reais congelados (I-O13) |
| `Transfer(address indexed from, address indexed to, uint256 indexed tokenId)` (herdado, ERC-721) | ReceivableNFT | mint, cessão e burn do recebível | API: detentor atual |
| `KycSet(address indexed account, uint64 validUntil)` | IdentityRegistry | `setKyc` | API e auditoria |
| `KycRevoked(address indexed account)` | IdentityRegistry | `revokeKyc` | API: negociações com detentor afetado |
| `Anchored(uint64 indexed fromSeq, uint64 indexed toSeq, bytes32 merkleRoot)` | AuditAnchor | `anchor` | `AuditVerifier` |
| `GasSponsored(address indexed sender, uint256 actualGasCost, PostOpMode mode)` | EscrowPaymaster | `postOp` | signer: limite de gasto por conta; SOC: alerta de consumo |
| `SponsorSignerUpdated(address oldSigner, address newSigner)` | EscrowPaymaster | `setSponsorSigner` | SOC |

## Ajuste nos diagramas existentes

O diagrama [`uml/state/negociacao-off-chain.mmd`](https://github.com/renancorreadev/smart-escrow/blob/main/docs/architecture/uml/state/negociacao-off-chain.mmd) do smart-escrow fala em "CounterpartFulfilled indexado". Neste catálogo, essa
transição corresponde a **`PaymentFunded`**, **`DeliveryDeposited`** ou **`CounterpartAttested`**, seguido de
`EscrowReady` quando as duas estiverem cumpridas. O diagrama será alinhado com os fluxos (P26).
