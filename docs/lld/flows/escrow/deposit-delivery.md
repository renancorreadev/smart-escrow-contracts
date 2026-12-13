# Escrow.depositDelivery

- ID: SC-ESCROW-DEPOSITDELIVERY
- Status: IMPLEMENTED (`src/Escrow.sol`, issue #8); revisão em `../../../security/reviews/2026-12-13-escrow-value-flows.md`
- Referências: D47, D63, D72, D82, D91, D92; T26; I-C1, I-C10
- Diagrama: `deposit-delivery.mmd`
- Responsabilidade: o vendedor deposita no escrow a contrapartida de entrega on-chain (ERC-20 ou ERC-721 da
  allowlist).
- Assinatura: `function depositDelivery() external nonReentrant`
- Chamador: a smart account do vendedor. Ela pode fazer `approve` + `depositDelivery` numa única `UserOperation`.
- Estados: `Active` → `Active` ou `Ready`. Pausa: **bloqueada** (D91).

## Pré-condições

| Nó | Condição | Erro |
| --- | --- | --- |
| C00 | sistema não pausado | `EnforcedPause()` |
| C01 | `msg.sender == seller` | `Unauthorized(msg.sender)` |
| C02 | `state == Active` | `InvalidState(state)` |
| C03 | `block.timestamp < deadline` | `DeadlinePassed(deadline)` |
| C04 | entrega on-chain | `WrongCounterpartKind()` |
| C05 | entrega ainda não cumprida | `AlreadyFulfilled()` |

## Effects, interactions e eventos

| Nó | Ação |
| --- | --- |
| E01 | `delivery.fulfilled = true` antes de transferir (CEI) |
| I01, C07 | ERC-20: `safeTransferFrom` do valor exato e checagem do saldo recebido (pega token com taxa ou rebase mesmo na allowlist) |
| I02, C08 | ERC-721: `transferFrom` (sem `onERC721Received`, D92) e checagem de `ownerOf` |
| V01 | `DeliveryDeposited(escrowId, asset, amountOrId)` |
| E02, V02 | se o pagamento já estava cumprido: `Ready` e `EscrowReady` |

## Pós-condições e invariantes

- O escrow custodia exatamente o valor (ou o token) da entrega (I-C1). A entrega on-chain nunca é atestada (I-C10).

## Cenários de ataque e falha

| Cenário | Resultado |
| --- | --- |
| Terceiro tenta depositar pelo vendedor | `Unauthorized`: só o dono da contrapartida deposita |
| Token com taxa ou rebase passou pela allowlist | `BalanceMismatch`: nada fica parcialmente depositado |
| Token reentra durante a transferência | `nonReentrant` e estado já gravado |
| ERC-721 sem aprovação ao escrow | revert do próprio token; o vendedor refaz com `approve` na mesma `UserOperation` |

## Testes

Sucesso ERC-20 e ERC-721 (fica `Active`; fica `Ready` se o pagamento já estava feito); um revert por erro
(R00–R09); fuzz com token que cobra taxa; `test_RevertWhen_DepositByNonSeller`; limite no deadline.

## Origem dos requisitos

| Nó | Regra | Origem | Status |
| --- | --- | --- | --- |
| C01 | só o vendedor deposita a entrega | D82 (PROP-16) | APPROVED |
| C03 | `now < deadline` | D72 (PROP-06) | APPROVED |
| C07 | checagem de saldo recebido | D47, T26 | APPROVED |
| I02, C08 | ERC-721 por `transferFrom` + `ownerOf` | D92 (PROP-20) | APPROVED |
| C08 | erro `DeliveryNotReceived` | D98 | APPROVED |
