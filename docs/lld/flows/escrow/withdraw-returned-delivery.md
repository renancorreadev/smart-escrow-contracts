# Escrow.withdrawReturnedDelivery

- ID: SC-ESCROW-WITHDRAWRETURNEDDELIVERY
- Status: IMPLEMENTED (`src/Escrow.sol`, issue #9); revisão em `../../../security/reviews/2026-12-13-escrow-dispute-refund.md`
- Referências: D55, D92, D99, D105; ADR 0008; I-C1, I-C5
- Diagrama: `withdraw-returned-delivery.mmd`
- Responsabilidade: devolver ao vendedor a entrega on-chain que estava no escrow quando a negociação foi
  reembolsada. Separada do `refund` para que um token problemático não trave o reembolso do comprador (D99).
- Assinatura: `function withdrawReturnedDelivery() external nonReentrant`
- Chamador: o vendedor (sua smart account). O destino é sempre o próprio vendedor (D105).
- Estados: só em `Refunded`. Pausa: **liberada** (D99): é uma saída, como o `refund`.

## Pré-condições

| Nó | Condição | Erro |
| --- | --- | --- |
| C01 | `state == Refunded` | `InvalidState` |
| C02 | `msg.sender == seller` | `Unauthorized` |
| C03 | há devolução pendente | `NothingToWithdraw()` |

## Effects, interactions e eventos

Zera `deliveryReturnPending` antes de transferir (CEI) e devolve o ativo ao `seller`: ERC-20 por `safeTransfer`,
ERC-721 por `transferFrom` (D92). Se a transferência falhar, tudo reverte e a devolução continua pendente: o
vendedor tenta de novo quando o token liberar. Emite `DeliveryReturnWithdrawn`.

## Por que o destino é sempre o vendedor (D105)

Tokens de mercado podem bloquear um endereço: lista de bloqueio do emissor (sanção, ordem judicial), registro de
identidade de token regulado (ERC-3643) ou pausa do token. Se o bloqueio for uma decisão do emissor ou de uma
autoridade, deixar o vendedor escolher outro destino seria a rota para **contornar o congelamento**. Por isso não há
parâmetro de destino: com o token pausado, o vendedor retira quando ele voltar; com o endereço bloqueado, o ativo
fica no escrow até a situação se resolver fora da chain.

## Cenários

| Cenário | Resultado |
| --- | --- |
| Terceiro tenta retirar | `Unauthorized` |
| Retirada repetida | `NothingToWithdraw` |
| Token pausado pelo emissor | revert; a devolução fica pendente e pode ser retirada depois |
| Vendedor na lista de bloqueio do token | revert; o ativo fica no escrow (não há rota alternativa, de propósito) |
| Reembolso sem entrega on-chain (entrega off-chain ou não depositada) | `NothingToWithdraw` |

## Testes

Retirada ERC-20 e ERC-721; cada revert; `test_Withdraw_WorksWhilePaused`;
`test_Withdraw_StaysPendingWhenTokenReverts`; `test_Withdraw_StaysPendingWhenSellerBlocklisted`; invariante: depois
da retirada, o escrow não guarda nenhum ativo.

## Origem dos requisitos

| Nó | Regra | Origem | Status |
| --- | --- | --- | --- |
| — | devolução em padrão *pull* | D99 | APPROVED |
| M01 | liberada na pausa | D99 | APPROVED |
| I02 | ERC-721 por `transferFrom` | D92 | APPROVED |
| — | destino sempre o próprio vendedor | D105 | APPROVED |
