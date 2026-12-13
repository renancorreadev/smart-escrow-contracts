# EscrowFactory.revokeVoucher

- ID: SC-ESCROWFACTORY-REVOKEVOUCHER
- Status: IMPLEMENTED (issue #7; testes em `test/integration/concrete/escrow-factory/revoke-voucher/`)
- Referências: D52, D61, D66, D91; ADR 0001; T23
- Diagrama: `revoke-voucher.mmd`
- Responsabilidade: impedir que uma negociação cancelada na API (D52) seja criada on-chain com um voucher já emitido.
- Assinatura: `function revokeVoucher(bytes32 escrowId) external restricted`
- Chamador: endereço do signer com `TERMS_APPROVER`, atraso zero (D66).
- Pausa: **liberada** (D91): revogar é sempre seguro.

## Pré-condições

| Nó | Condição | Erro |
| --- | --- | --- |
| C01 | `TERMS_APPROVER` com atraso zero | `AccessManagedUnauthorized` |
| C02 | voucher ainda não usado nem revogado | `VoucherAlreadyUsed` ou `VoucherIsRevoked` |

## Corrida com a criação

O comprador pode enviar `createEscrow` ao mesmo tempo que a plataforma envia `revokeVoucher`. Vence a transação
minerada primeiro:

| Quem minera primeiro | Resultado | O que a API faz |
| --- | --- | --- |
| `revokeVoucher` | `createEscrow` reverte com `VoucherIsRevoked` | a negociação fica `CANCELLED` |
| `createEscrow` | `revokeVoucher` reverte com `VoucherAlreadyUsed` | a negociação existe on-chain; o cancelamento vira reembolso, que exige o prazo vencido ou uma disputa |

Por isso, a API só considera a negociação cancelada **depois** de indexar `VoucherRevoked`. Essa regra é do
backend.

## Reemissão (D61)

O status `Revoked` é por `escrowId`: uma negociação cancelada não pode ter o voucher reemitido. Reemissão vale só
para voucher **vencido**, que continua `Unused`.

## Testes

Revogar e depois tentar criar (reverte); criar e depois tentar revogar (reverte); revogar duas vezes; revogar
durante a pausa; chamada sem o papel.

## Origem dos requisitos

| Regra | Origem | Status |
| --- | --- | --- |
| revogação on-chain pelo `TERMS_APPROVER` | D66 | APPROVED |
| liberada na pausa | D91 | APPROVED |
| reemissão só de voucher vencido, nunca de revogado | D102 | APPROVED |
