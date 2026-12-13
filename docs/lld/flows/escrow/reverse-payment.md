# Escrow.reversePayment

- ID: SC-ESCROW-REVERSEPAYMENT
- Status: IMPLEMENTED (`src/Escrow.sol`, issue #9); revisão em `../../../security/reviews/2026-12-13-escrow-dispute-refund.md`
- Referências: D113, D133, D135; ADR 0016; T50, T53; I-C4, I-C5, I-C16, I-C17, I-C18, I-O19
- Diagrama: `reverse-payment.mmd`
- Responsabilidade: desfazer **uma** negociação ainda não liquidada quando o Pix que a financiou é devolvido por
  fraude (MED). O BRL é queimado e o banco devolve os reais **à conta que pagou o Pix**, pelo próprio MED.
- Assinatura: `function reversePayment(bytes32 reversalCommitment) external nonReentrant`
- Chamador: endereço do signer com `PAYMENT_REVERSER`, atraso zero (via `hasRole`, como a D62).
- Estados: `Active`, `Ready` ou `Disputed`, com o pagamento emitido → `Refunded` (motivo `PaymentReversed`).
- Pausa: **bloqueada** (PROP-34).

## Fronteira de confiança

O contrato não sabe se houve MED. Antes de assinar esta tx, o signer exige duas coisas (D135, I-O19):

1. **Ordem de reversão assinada pelo banco:** mensagem EIP-712 `PaymentReversalOrder` com finalidade
   `REVERSE_PAYMENT`, `escrow`, valor, `pixId`, emissão e validade. O `pixId` precisa ser o **mesmo** da prova de
   conciliação que financiou esse escrow, que o signer guarda em `used_conciliation_proofs` (D131, PROP-35).
2. **Maker-checker:** asserções WebAuthn de dois operadores diferentes sobre o hash da ação, como na atestação acima
   da alçada (D40).

Uma escrow-api comprometida não forja nenhuma das duas. On-chain vai só o compromisso da ordem
(`reversalCommitment`, HMAC, D43).

## Pré-condições

| Nó | Condição | Erro |
| --- | --- | --- |
| C00 | sistema não pausado | `EnforcedPause()` |
| C01, C02 | `PAYMENT_REVERSER` com atraso zero | `Unauthorized`, `RoleHasExecutionDelay` |
| C03 | `state` em `Active`, `Ready` ou `Disputed` | `InvalidState(state)` |
| C04 | `payment.fulfilled == true` (há BRL para queimar) | `PaymentNotFunded()` |
| C05 | `reversalCommitment != 0` | `EmptyCommitment()` |

**Sem limite de tempo:** a reversão vale enquanto a negociação não estiver liquidada (D135). A carência (D133)
garante um tempo mínimo em que o `settle` é impossível; depois dela, a reversão continua possível até o `settle`.
Contestação depois da liquidação é o risco R5 (provisão).

## Effects, interactions e eventos

| Nó | Ação |
| --- | --- |
| V01 | `PaymentReversed(escrowId, reversalCommitment)` |
| — | `_refund(RefundReason.PaymentReversed)`: o mesmo subfluxo do reembolso (`flows/escrow/refund`). `state = Refunded` antes das chamadas (CEI); `BRL.burn(amount)`; entrega on-chain depositada fica com devolução *pull* ao vendedor (D99); `ReceivableNFT.burn()`; `Refunded(escrowId, buyer, amount, PaymentReversed)` |

Em `Disputed`, a disputa termina junto: o estado vira `Refunded` e o árbitro não decide mais.

## Pós-condições e invariantes

- Estado terminal (I-C4), um desfecho só (I-C5), saldo de BRL zero (I-C16), NFT queimado.
- Nunca reverte negociação liquidada: `Settled` e `PaymentHeld` estão fora de C03 (I-C18).
- Off-chain: o Pix de volta vai **sempre à conta de origem do Pix de entrada**, nunca a uma conta informada pelo
  comprador (D135); o `eventId` do `Refunded` deduplica (I-O14).

## Cenários de ataque e falha

| Cenário | Resultado |
| --- | --- |
| Chave `PAYMENT_REVERSER` roubada | sem a ordem do banco e as duas aprovações, o signer não assina. Se o próprio signer for contornado, o dano é cancelar negociações abertas: o dinheiro volta ao pagador original, não ao atacante; o Safe revoga o papel na hora e o SOC alerta em todo `PaymentReversed` (T53) |
| Reverter negociação já liquidada para "recuperar" o pagamento | `InvalidState` (I-C18) |
| Reverter sem BRL emitido | `PaymentNotFunded` |
| Ordem do banco sobre outro Pix | o signer recusa: o `pixId` não é o que financiou esse escrow (PROP-35) |
| Corrida entre `settle` e `reversePayment` depois da carência | só um passa (estados terminais); se o `settle` vencer, vale o R5 |
| Vendedor já despachou o bem físico | a reversão devolve o dinheiro à vítima e o vendedor fica sem o pagamento. Mitigação (D137): o app orienta o envio só depois de `settlementReleaseAt()`; quem envia antes assume o risco, e isso fica explícito no aceite dos termos |
| Sistema pausado | bloqueada (PROP-34): durante um incidente, nenhum papel privilegiado move negociação |

## Testes

Sucesso em `Active`, `Ready` e `Disputed`, com entrega ERC-20, ERC-721 e off-chain; motivo `PaymentReversed` no
evento; `test_RevertWhen_ReversePaymentSettled`, `test_RevertWhen_ReversePaymentHeld`,
`test_RevertWhen_ReversePaymentNotFunded`, `test_RevertWhen_ReversePaymentByStranger`,
`test_RevertWhen_ReversePaymentWithDelayedRole`, `test_RevertWhen_ReversePaymentPaused`; invariantes I-C16 e I-C18
com handler que mistura `settle`, `refund` e `reversePayment`.

## Origem dos requisitos

| Nó | Regra | Origem | Status |
| --- | --- | --- | --- |
| C01, C02 | papel `PAYMENT_REVERSER` com atraso zero | D135 | APPROVED |
| C03 | só negociação não liquidada | D135 | APPROVED |
| C00 | bloqueada na pausa | D136 (PROP-34) | APPROVED |
| — | ordem do banco amarrada ao `pixId` da conciliação | D136 (PROP-35) | APPROVED |
| — | vendedor orientado a enviar só depois da carência | D137 | APPROVED |
| — | maker-checker no signer | D135 | APPROVED |
| — | Pix de volta à conta de origem | D135 | APPROVED |
