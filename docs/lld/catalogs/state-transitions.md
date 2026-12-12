# Transições de estado do Escrow

> Status: **PROPOSED**. Fonte visual: [`uml/state/negociacao-on-chain.mmd`](https://github.com/renancorreadev/smart-escrow/blob/main/docs/architecture/uml/state/negociacao-on-chain.mmd) no smart-escrow. Tempo em segundos
> (`block.timestamp`); fronteiras da PROP-06 (D72). `holderOk` = detentor atual do NFT com KYC válido.

| Origem | Função | Guarda | Destino | Efeitos | Eventos |
| --- | --- | --- | --- | --- | --- |
| — | `initialize` (pela factory) | chamada na tx do CREATE2 | `Active` | grava partes, contrapartidas, deadline, `feeBps`, `settlementHold`; mint do NFT ao vendedor | (`EscrowCreated` na factory) |
| `Active` | `fundPayment` | `BRL_MINTER`; `now < deadline`; pagamento pendente | `Active` ou `Ready` | `payment.fulfilled = true`; `paymentFundedAt = now` (início da carência, D133); mint de `payment.amount` BRL para o escrow | `PaymentFunded`; `EscrowReady` se a entrega já estiver cumprida |
| `Active` | `depositDelivery` | vendedor; entrega on-chain pendente; `now < deadline` | `Active` ou `Ready` | `delivery.fulfilled = true`; ativo transferido ao escrow | `DeliveryDeposited`; `EscrowReady` se o pagamento já estiver cumprido |
| `Active` | `attest` | `ATTESTOR`; entrega off-chain pendente; `declaredAmount == delivery.amountOrId`; `now < deadline` | `Active` ou `Ready` | `delivery.fulfilled = true`; grava `evidenceCommitment` | `CounterpartAttested`; `EscrowReady` se o pagamento já estiver cumprido |
| `Active` | `refund` | `now >= deadline` | `Refunded` | queima o BRL (se houver); marca a entrega on-chain como devolução pendente (D99); queima o NFT | `Refunded(DeadlinePassed)` |
| `Active`, `Ready` | `openDispute` | comprador ou vendedor | `Disputed` | grava `disputeOpenedAt`, `disputeOpenedBy`, `disputeReasonCommitment` | `DisputeOpened` |
| `Ready` | `settle` | chamador permitido (D53); `now >= paymentFundedAt + settlementHold` (D133); `holderOk` | `Settled` | queima todo o BRL (líquido + taxa); entrega ao comprador; queima o NFT | `Settled` |
| `Ready` | `settle` | chamador permitido; carência cumprida; **não** `holderOk` | `PaymentHeld` | queima a taxa; guarda `heldNetAmount`; entrega ao comprador; NFT continua | `PaymentHeld` |
| `Disputed` | `resolveDispute(DeliveryFulfilled)` | árbitro com `ARBITER`; `now < arbitrationEndsAt()`; pagamento cumprido; carência cumprida (PROP-31) | `Settled` ou `PaymentHeld` | igual ao `settle`; uma entrega off-chain ainda pendente passa a cumprida pela decisão | `DisputeResolved`; `Settled` ou `PaymentHeld` |
| `Active`, `Ready`, `Disputed` | `reversePayment` | `PAYMENT_REVERSER`; pagamento cumprido; sistema não pausado (PROP-34) | `Refunded` | igual ao `refund` (BRL queimado, devolução *pull* da entrega, NFT queimado); encerra a disputa, se houver | `PaymentReversed`; `Refunded(PaymentReversed)` |
| `Disputed` | `resolveDispute(Refund)` | árbitro com `ARBITER`; antes de 24 dias | `Refunded` | igual ao `refund` | `DisputeResolved`; `Refunded(ArbiterDecision)` |
| `Disputed` | `refund` | `now >= disputeOpenedAt + 24 days` | `Refunded` | igual ao `refund` | `Refunded(ArbitrationExpired)` |
| `Disputed` | `reassignArbiter` | Timelock; substituto com `ARBITER` | `Disputed` | troca `arbiter`; o prazo **não** reinicia (D71) | `ArbiterReassigned` |
| `PaymentHeld` | `releaseHeldPayment` | `holderOk` | `Settled` | queima `heldNetAmount`; queima o NFT | `HeldPaymentReleased` |
| `Refunded` | `withdrawReturnedDelivery` | vendedor; devolução pendente | `Refunded` | `deliveryReturnPending = false`; ativo devolvido ao destino do vendedor | `DeliveryReturnWithdrawn` |

## Questões que estas transições levantam

- ~~`resolveDispute(DeliveryFulfilled)` com o pagamento pendente~~ → resolvido pela **D92**: exige
  `payment.fulfilled` e, com entrega on-chain, o ativo depositado (D100).
- ~~Disputa aberta em `Active` após o deadline~~ → resolvido pela **D92**: `openDispute` em `Active` exige
  `now < deadline`.
- ~~Disputas param durante a pausa, mas o prazo de 24 dias continua correndo~~ → resolvido pela **D94**: as guardas
  de `resolveDispute` e `refund` em `Disputed` usam `arbitrationEndsAt()`, que desconta o tempo pausado.
- PROP-23 e PROP-24 foram aprovadas (D92).
- **Carência e MED (D133, D135):** em `Ready` durante a carência, nenhuma saída de valor existe além da reversão;
  `refund` continua reverter em `Ready` (D51). `PaymentHeld` e `Settled` nunca revertem (I-C18): a partir da
  liquidação, contestação é o risco R5.
