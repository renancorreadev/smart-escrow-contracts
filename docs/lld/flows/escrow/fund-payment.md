# Escrow.fundPayment

- ID: SC-ESCROW-FUNDPAYMENT
- Status: IMPLEMENTED (`src/Escrow.sol`, issue #8); revisão em `../../../security/reviews/2026-12-13-escrow-value-flows.md`
- Referências: D62, D75, D76, D78, D81, D82, D86, D91, D114, D133; ADR 0003, ADR 0016; T39; I-C14, I-C15, I-C17,
  I-O13, I-O17
- Diagrama: `fund-payment.mmd`
- Responsabilidade: cumprir a contrapartida de pagamento emitindo, no próprio escrow, o BRL que representa os reais
  congelados na conta bolsão.
- Assinatura: `function fundPayment(bytes32 pixRefCommitment) external nonReentrant`
- Chamador: endereço do signer com `BRL_MINTER`, atraso zero (D62).
- Estados: `Active` → `Active` ou `Ready`. Pausa: **bloqueada** (D91).

## Fronteira de confiança

O contrato **não sabe se houve Pix**. Antes de assinar esta tx, o signer confere a prova de conciliação tipada
assinada pelo sistema do banco: domínio, finalidade, escrow, valor, id do Pix (uso único) e validade (D114, I-O17). Aqui só vai o compromisso dessa referência
(`pixRefCommitment`, HMAC, D43), para a trilha. A garantia on-chain é que a emissão é **exata, única e só para
este escrow** (D78).

## Pré-condições

| Nó | Condição | Erro |
| --- | --- | --- |
| C00 | sistema não pausado (`factory.paused()`) | `EnforcedPause()` |
| C01, C02 | `BRL_MINTER` com atraso zero | `Unauthorized`, `RoleHasExecutionDelay` |
| C03 | `state == Active` | `InvalidState(state)` |
| C04 | `block.timestamp < deadline` | `DeadlinePassed(deadline)` |
| C05 | pagamento ainda não cumprido | `AlreadyFulfilled()` |
| C06 | `pixRefCommitment != 0` | `EmptyCommitment()` |

## Effects, interactions e eventos

| Nó | Ação |
| --- | --- |
| E01 | `payment.fulfilled = true` e `paymentFundedAt = block.timestamp` antes da chamada externa (CEI). `paymentFundedAt` marca o início da carência do `settle` (D133) |
| I02 | `BrlToken.mint(amount)`: o token confere `factory.isEscrow(msg.sender)` e emite para o próprio escrow |
| C07 | confere o saldo recebido (defensivo; o BRL é nosso e não cobra taxa, mas a checagem custa pouco e pega erro de upgrade) |
| V01 | `PaymentFunded(escrowId, amount, pixRefCommitment)` |
| E02, V02 | se a entrega já estava cumprida: `Ready` e `EscrowReady(escrowId)` |

## Pós-condições e invariantes

- Saldo de BRL do escrow = `payment.amountOrId`; `totalSupply` do BRL cresceu exatamente esse valor (I-C14, I-C15).
- Uma segunda chamada reverte em C05: não há emissão em dobro, nem com a chave `BRL_MINTER` roubada (T39).

## Cenários de ataque e falha

| Cenário | Resultado |
| --- | --- |
| Chave `BRL_MINTER` roubada tenta emitir sem Pix | o contrato aceita uma vez por negociação, no valor exato; a barreira contra "pagar sem Pix" é o signer com a prova assinada (D86) |
| Emissão em dobro (reenvio da tx, réplica do tx-manager) | `AlreadyFulfilled`; o tx-manager também deduplica pela `idempotencyKey` |
| Pix confirmado depois do deadline | `DeadlinePassed`: o banco devolve o Pix ao comprador (processo off-chain) |
| Papel concedido com atraso | `RoleHasExecutionDelay`: papel com atraso não age direto na negociação |

## Testes

Sucesso (fica `Active`; fica `Ready` se a entrega já estava cumprida); um revert por erro (R00–R08);
`test_RevertWhen_FundPaymentTwice`; `test_FundPayment_BlockedWhenPaused`; limite `block.timestamp == deadline`
(reverte); invariantes I-C14 e I-C15 com handler.

## Origem dos requisitos

| Nó | Regra | Origem | Status |
| --- | --- | --- | --- |
| C00 | bloqueada na pausa global | D68, D91 | APPROVED |
| C01, C02 | `hasRole` com atraso zero | D62 | APPROVED |
| C04 | `now < deadline` | D72 (PROP-06) | APPROVED |
| C05, S01 | valor exato, uma vez | D78 | APPROVED |
| I02 | emissão via escrow | D82 (PROP-14) | APPROVED |
| C06 | compromisso não vazio | D98 | APPROVED |
| C07 | checagem de saldo recebido | D100 | APPROVED |
| E01 | `paymentFundedAt` inicia a carência | D133 | APPROVED |
