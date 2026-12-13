# Escrow.resolveDispute

- ID: SC-ESCROW-RESOLVEDISPUTE
- Status: IMPLEMENTED (`src/Escrow.sol`, issue #9); revisão em `../../../security/reviews/2026-12-13-escrow-dispute-refund.md`
- Referências: D14, D54, D56, D67, D71, D91, D92, D94; ADR 0008; T28; I-C5, I-C6
- Diagrama: `resolve-dispute.mmd`
- Responsabilidade: o árbitro decide a disputa, levando à liquidação ou ao reembolso.
- Assinatura: `function resolveDispute(Outcome outcome) external nonReentrant`
- Chamador: o árbitro da negociação, que ainda precisa ter o papel `ARBITER` (D67).
- Estados: `Disputed` → `Settled`, `PaymentHeld` ou `Refunded`. Pausa: **bloqueada** (D91); o prazo não corre
  durante a pausa (D94).

## Pré-condições

| Nó | Condição | Erro |
| --- | --- | --- |
| C00 | sistema não pausado | `EnforcedPause()` |
| C01 | `state == Disputed` | `InvalidState` |
| C02 | `msg.sender == arbiter` | `NotArbiter` |
| C03 | árbitro ainda com `ARBITER`, atraso zero | `ArbiterRevoked` |
| C04 | `block.timestamp < arbitrationEndsAt()` | `ArbitrationPeriodOver` |
| C06 | decisão pela entrega exige o BRL emitido | `PaymentNotFunded()` (D92) |
| C09 | decisão pela entrega só depois da carência, como no `settle` | `SettlementHoldActive(releaseAt)` (D133, PROP-31) |
| C08 | decisão pela entrega com entrega on-chain exige o ativo depositado | `DeliveryNotDeposited()` |

## Os dois desfechos

| Decisão | Efeito |
| --- | --- |
| `DeliveryFulfilled` | se a entrega é off-chain e estava pendente, a decisão a dá por cumprida; depois, o mesmo `_settle` do `settle` (`Settled` ou `PaymentHeld` conforme o KYC do detentor) |
| `Refund` | o mesmo `_refund` do `refund`, com motivo `ArbiterDecision` |

O `DisputeResolved` é emitido antes do subfluxo, e o subfluxo emite `Settled`, `PaymentHeld` ou `Refunded`. Se
o subfluxo reverter, nenhum dos eventos persiste.

## Cenários de ataque e falha

| Cenário | Resultado |
| --- | --- |
| Árbitro com chave roubada | revogação imediata pelo Safe (D41) → `ArbiterRevoked`; a governança nomeia um substituto (D71) |
| Governança revoga um árbitro honesto para forçar o reembolso | o substituto nomeado via timelock decide; o prazo continua (D71) |
| Decisão pela entrega sem dinheiro no escrow | `PaymentNotFunded` |
| Decisão pela entrega on-chain sem o ativo depositado | `DeliveryNotDeposited`: o árbitro só pode decidir `Refund` |
| Decisão depois do prazo | `ArbitrationPeriodOver`; vale o `refund` por qualquer conta |
| Árbitro decide durante a pausa | `EnforcedPause`; o prazo fica congelado (D94) |
| Disputa aberta para liquidar antes do fim da carência | `SettlementHoldActive`; o árbitro espera a carência acabar ou decide `Refund` (PROP-31) |
| MED chega com a disputa aberta | `reversePayment` encerra a negociação (`Refunded`); o árbitro não decide mais (D135) |

## Testes

Cada desfecho com entrega on-chain e off-chain; com e sem KYC do detentor; cada revert (R00–R06);
`test_RevertWhen_ResolveAfterArbitrationPeriod` com pausa no meio; `test_RevertWhen_RevokedArbiterResolves`.

## Origem dos requisitos

| Nó | Regra | Origem | Status |
| --- | --- | --- | --- |
| C02, C03 | árbitro da negociação, com o papel | D56, D67 | APPROVED |
| C04 | prazo de 24 dias descontando a pausa | D54, D94 | APPROVED |
| C06 | pagamento cumprido | D92 (PROP-23) | APPROVED |
| C09 | carência também na decisão pela entrega | D136 (PROP-31) | APPROVED |
| C08 | entrega on-chain depositada para decidir pela entrega | D100 | APPROVED |
| E01 | decisão do árbitro cumpre a entrega off-chain | D100 | APPROVED |
