# IdentityRegistry: setKyc e revokeKyc

- IDs: SC-IDENTITYREGISTRY-SETKYC, SC-IDENTITYREGISTRY-REVOKEKYC
- Status: PROPOSED
- Referências: D26, D43, D44, D72, D91; T37; I-C8
- Diagrama: `identity-registry.mmd`
- Responsabilidade: dizer, por endereço, se há KYC válido. Nada de dado pessoal on-chain: só a validade.

## Regras

| Função | Quem | Pausa | Regras |
| --- | --- | --- | --- |
| `setKyc(account, validUntil)` | `KYC_REGISTRAR`, atraso zero | **bloqueada** | `account` não nulo; `validUntil` no futuro |
| `revokeKyc(account)` | `KYC_REGISTRAR`, atraso zero | **liberada** | `account` não nulo; grava `validUntil = 0`; idempotente |
| `isVerified(account)` | qualquer (view) | — | `validUntil[account] > block.timestamp` (D72, PROP-08) |

O KYC **expira sozinho** quando o prazo passa, sem transação. Quem precisa da informação (factory na criação, NFT
na transferência, escrow no settle) consulta na hora.

## Fronteira de confiança

O contrato não sabe quem a pessoa é: confia no `KYC_REGISTRAR`, que só registra a partir de mensagem autenticada do
sistema de KYC do banco (T37). A integridade do KYC é off-chain.

## Efeito sobre negociações abertas

| Mudança | Efeito |
| --- | --- |
| KYC do detentor revogado antes do settle | o settle vai para `PaymentHeld` (D44) |
| KYC do destino revogado | a cessão do recebível para ele reverte |
| KYC de comprador ou vendedor revogado depois da criação | nenhum: o KYC das partes só é conferido na criação (D72) |

## Testes

Registro e expiração natural; revogação durante a pausa; registro bloqueado na pausa; chamada sem o papel; efeito
da revogação num settle em andamento.

## Origem dos requisitos

| Regra | Origem | Status |
| --- | --- | --- |
| só a validade por endereço | D72 (PROP-08), D43 | APPROVED |
| registrar bloqueado e revogar liberado na pausa | D91 | APPROVED |
| `InvalidAccount` para endereço nulo | D104 | APPROVED |
| `revokeKyc` idempotente | D104 | APPROVED |
