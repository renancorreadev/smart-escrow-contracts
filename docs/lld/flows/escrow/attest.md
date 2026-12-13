# Escrow.attest

- ID: SC-ESCROW-ATTEST
- Status: IMPLEMENTED (`src/Escrow.sol`, issue #8); revisão em `../../../security/reviews/2026-12-13-escrow-value-flows.md`
- Referências: D13, D36, D40, D48, D50, D59, D62, D91; ADR 0003, ADR 0005; T09, T12, T13; I-C10, I-C11, I-O6
- Diagrama: `attest.mmd`
- Responsabilidade: marcar a contrapartida de entrega off-chain (bem físico, serviço) como cumprida, com o
  compromisso da evidência.
- Assinatura: `function attest(bytes32 evidenceCommitment, uint256 declaredAmount) external`
- Chamador: endereço do signer com `ATTESTOR`, atraso zero (D62).
- Estados: `Active` → `Active` ou `Ready`. Pausa: **bloqueada** (D91).

## Fronteira de confiança

| O contrato verifica | Só o off-chain verifica |
| --- | --- |
| papel `ATTESTOR`, estado, prazo, tipo da contrapartida, compromisso não vazio | se a evidência é verdadeira (T09) |
| `declaredAmount == delivery.amountOrId` (D50) | aprovação do maker e, acima de R$ 50.000, do checker, com passkeys conferidas pelo signer contra o registro próprio (D40, D48, D59) |

O `declaredAmount` é o que o signer usa para aplicar a alçada. Como o contrato reverte se ele divergir do valor
registrado, o signer aplica a alçada sobre um valor garantido on-chain, sem confiar na escrow-api (D50).

## Pré-condições

| Nó | Condição | Erro |
| --- | --- | --- |
| C00 | sistema não pausado | `EnforcedPause()` |
| C01, C02 | `ATTESTOR` com atraso zero | `Unauthorized`, `RoleHasExecutionDelay` |
| C03, C04 | `Active` e `now < deadline` | `InvalidState`, `DeadlinePassed` |
| C05, C06 | entrega off-chain ainda não cumprida | `WrongCounterpartKind`, `AlreadyFulfilled` |
| C07 | compromisso da evidência não vazio | `EmptyCommitment()` |
| C08 | valor declarado igual ao registrado | `AmountMismatch(declared, expected)` |

## Effects e eventos

Sem chamada externa que mude estado: só grava o compromisso da evidência, marca a entrega como cumprida e emite
`CounterpartAttested`. Se o pagamento já estava feito, passa a `Ready` e emite `EscrowReady`. Por não ter
interação externa de valor, dispensa `nonReentrant`.

## Cenários de ataque e falha

| Cenário | Resultado |
| --- | --- |
| escrow-api ou tx-manager comprometido pede atestação sem aprovação | o signer recusa por falta de prova (D40); o contrato nem chega a ser chamado |
| `declaredAmount` menor para fugir da alçada | `AmountMismatch` (D50) |
| Atestar entrega on-chain | `WrongCounterpartKind` (I-C10) |
| Atestação repetida (reenvio da tx) | `AlreadyFulfilled` |
| Atestação depois do prazo | `DeadlinePassed`; a negociação segue para reembolso |

## Testes

Sucesso (fica `Active`; fica `Ready` se o pagamento já estava feito); um revert por erro (R00–R08); fuzz de
`declaredAmount`; `test_RevertWhen_AttestOnChainDelivery`; `test_Attest_BlockedWhenPaused`.

## Origem dos requisitos

| Nó | Regra | Origem | Status |
| --- | --- | --- | --- |
| C01, C02 | `ATTESTOR` com atraso zero | D39, D62 | APPROVED |
| C04 | `now < deadline` | D72 (PROP-06) | APPROVED |
| C05 | só entrega off-chain é atestada | I-C10 | APPROVED |
| C08 | valor declarado = valor registrado | D50 | APPROVED |
| C07 | compromisso não vazio | D98 | APPROVED |
