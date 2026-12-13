# Escrow.refund (e o subfluxo `_refund`)

- ID: SC-ESCROW-REFUND
- Status: IMPLEMENTED (`src/Escrow.sol`, issue #9); revisão em `../../../security/reviews/2026-12-13-escrow-dispute-refund.md`
- Referências: D15, D51, D54, D55, D60, D77, D91, D92, D94, D99, D100; ADR 0008; T16, T28; I-C4, I-C5, I-C6,
  I-C13, I-C16
- Diagrama: `refund.mmd`
- Responsabilidade: desfazer a negociação quando o prazo vence sem as duas contrapartidas cumpridas, ou quando a
  arbitragem vence sem decisão; garantir que o dinheiro nunca fique preso.
- Assinatura: `function refund() external nonReentrant`
- Chamador: **qualquer conta** (sem keeper, D15).
- Estados: `Active` (após o deadline) ou `Disputed` (após `arbitrationEndsAt()`) → `Refunded`.
- Pausa: **liberada** (D55, D91). É a única função de valor que não consulta `factory.paused()`.

## Pré-condições

| Nó | Condição | Erro | Motivo |
| --- | --- | --- | --- |
| C01, C02 | `Active` e `block.timestamp >= deadline` | `DeadlineNotReached` | o deadline é o prazo para cumprir (D51) |
| C03, C04 | `Disputed` e `block.timestamp >= arbitrationEndsAt()` | `ArbitrationPeriodActive` | 24 dias sem decisão, descontado o tempo pausado (D54, D94) |
| — | qualquer outro estado | `InvalidState` | em `Ready` só existe `settle` (D51); `PaymentHeld` e terminais não reembolsam |

**Interação com a pausa:** durante a pausa, o relógio da arbitragem para (D94). Na prática, só negociações em
`Active` com o prazo vencido são reembolsáveis durante uma pausa; as disputas voltam a contar quando a pausa acaba.

## Subfluxo `_refund(reason)` (também usado por `resolveDispute(Refund)` e por `reversePayment`)

Motivos (`RefundReason`): `DeadlinePassed`, `ArbiterDecision`, `ArbitrationExpired` e `PaymentReversed` (MED, D135).
Em todos eles, o Pix de volta vai à **conta de origem** do Pix de entrada (D135).

| Nó | Ação |
| --- | --- |
| E01 | `state = Refunded` antes de qualquer chamada (CEI) |
| I02 | se o BRL foi emitido: `BRL.burn(amount)`; o banco devolve o Pix ao comprador ao ver o evento (D77) |
| E02 | se a entrega on-chain foi depositada: `deliveryReturnPending = true`. **Nenhuma transferência ao vendedor aqui** (padrão *pull*, D99): ele retira depois com `withdrawReturnedDelivery()` |
| I05 | `ReceivableNFT.burn()`: o recebível é extinto sem pagamento (D60) |
| V01 | `Refunded(escrowId, buyer, paidAmount, reason)`, com `paidAmount = 0` se o BRL nunca foi emitido (D100) |

As únicas chamadas externas são ao `BrlToken` e ao `ReceivableNFT`, que são contratos nossos e sem callback. O
token de terceiros da entrega não é tocado no reembolso.

## Pós-condições e invariantes

Estado terminal (I-C4); saldo de BRL zero (I-C16); NFT queimado; um desfecho só (I-C5). A entrega on-chain, se
houver, continua no escrow até o vendedor retirá-la (ver `withdraw-returned-delivery`).

## Cenários de ataque e falha

| Cenário | Resultado |
| --- | --- |
| Chamar `refund` em `Ready` para desfazer uma troca cumprida | `InvalidState` (D51) |
| Corrida entre o último `fundPayment` e o `refund` no deadline | fronteiras exclusivas: ações com `<`, reembolso com `>=` (PROP-06); só um dos dois passa |
| Sistema pausado | o reembolso funciona (I-C13) |
| Token de entrega bloqueia a devolução ao vendedor (vendedor na lista de bloqueio do token, token pausado) | o reembolso se completa assim mesmo; só a retirada do vendedor fica pendente até o token liberar (D99) |

## Testes

Reembolso em `Active` no deadline exato (passa) e um segundo antes (reverte); em `Disputed` antes e depois de
`arbitrationEndsAt()`, com e sem pausa no meio; com e sem BRL emitido; com entrega ERC-20, ERC-721 e off-chain;
`test_Refund_WorksWhilePaused`; `test_RevertWhen_RefundInReady`; invariantes I-C5, I-C13 e I-C16.

## Origem dos requisitos

| Nó | Regra | Origem | Status |
| --- | --- | --- | --- |
| M01 | sem checagem de pausa | D55, D91 | APPROVED |
| C02 | `>= deadline` | D51, D72 (PROP-06) | APPROVED |
| C04 | prazo de arbitragem descontando a pausa | D54, D94 | APPROVED |
| I02 | queima do BRL e Pix de volta | D77 | APPROVED |
| E02 | devolução da entrega em padrão *pull* | D99 | APPROVED |
| I05 | recebível queimado sem pagamento | D60 | APPROVED |
| V01 | `paidAmount = 0` quando não houve emissão | D100 | APPROVED |
