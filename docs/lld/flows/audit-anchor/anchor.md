# AuditAnchor.anchor

- ID: SC-AUDITANCHOR-ANCHOR
- Status: IMPLEMENTED (`src/AuditAnchor.sol`, issue #4); revisão em `../../../security/reviews/2026-12-12-audit-anchor.md`
- Referências: D28, D38, D39, D73, D91; ADR 0006; T21; I-O8
- Diagrama: `anchor.mmd`
- Responsabilidade: gravar on-chain a raiz Merkle de cada lote da auditoria, numa sequência contínua, para provar
  que a trilha off-chain não foi reescrita.
- Assinatura: `function anchor(bytes32 merkleRoot, uint64 fromSeq, uint64 toSeq) external restricted`
- Chamador: endereço do signer com `AUDIT_ANCHOR`, a pedido do audit-service (D38, D57).
- Pausa: **liberada** (D91): a auditoria não para durante um incidente; é quando ela mais importa.

## Pré-condições

| Nó | Condição | Erro |
| --- | --- | --- |
| C01 | `AUDIT_ANCHOR` com atraso zero | `AccessManagedUnauthorized` |
| C02 | raiz não vazia | `EmptyRoot()` |
| C03 | `fromSeq == lastToSeq + 1` (o primeiro lote começa em 1) | `NonSequentialAnchor(expected, fromSeq)` |
| C04 | `toSeq >= fromSeq` | `InvalidRange(fromSeq, toSeq)` |
| C05 | no máximo `AUDIT_MAX_BATCH_SIZE` (1.000.000) eventos no lote (OPEN-32) | `BatchTooLarge(size, maxSize)` |

## Effects e eventos

Grava `rootOf[toSeq] = merkleRoot`, avança `lastToSeq` e emite `Anchored(fromSeq, toSeq, merkleRoot)`.

## O que a âncora prova, e o que não prova

| Prova | Não prova |
| --- | --- |
| que um lote com essa raiz existia naquele bloco | que os eventos do lote são verdadeiros |
| que nenhum evento de um lote ancorado foi alterado depois (a raiz deixaria de bater) | eventos depois da última âncora (janela entre âncoras, T21) |
| que não há buraco nem repetição na sequência ancorada | que o audit-service recebeu todos os eventos (isso é a I-O7, off-chain) |

## Cenários

| Cenário | Resultado |
| --- | --- |
| Reenvio da mesma âncora (retry do tx-manager) | `NonSequentialAnchor`; o tx-manager também deduplica pela raiz (D28) |
| Lote fora de ordem | `NonSequentialAnchor` |
| Chave `AUDIT_ANCHOR` comprometida ancora raiz falsa | a próxima verificação do `AuditVerifier` diverge e alerta; o Safe revoga o papel na hora (D101) |
| Chave `AUDIT_ANCHOR` comprometida tenta saltar a sequência para perto de `type(uint64).max` | `BatchTooLarge`: um lote avança no máximo 1.000.000 eventos, então esgotar a sequência exigiria cerca de 1,8 × 10¹³ transações (achado L-01, corrigido pela OPEN-32) |

## Testes

Primeira âncora em 1; sequência contínua; buraco, repetição e faixa invertida revertem; âncora durante a pausa;
chamada sem o papel.

## Origem dos requisitos

| Regra | Origem | Status |
| --- | --- | --- |
| âncora Merkle on-chain | D28 | APPROVED |
| sequência contínua | D73 (PROP-09) | APPROVED |
| liberada na pausa | D91 | APPROVED |
| UUPS | D73 | APPROVED |
| sequência começa em 1 | D104 | APPROVED |
| no máximo 1.000.000 eventos por lote | OPEN-32 (escolha do usuário em 2026-12-12) | APPROVED |
