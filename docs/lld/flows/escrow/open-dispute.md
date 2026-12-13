# Escrow.openDispute

- ID: SC-ESCROW-OPENDISPUTE
- Status: IMPLEMENTED (`src/Escrow.sol`, issue #9); revisão em `../../../security/reviews/2026-12-13-escrow-dispute-refund.md`
- Referências: D14, D43, D60, D91, D92, D94, D98; ADR 0008; T28; I-C7
- Diagrama: `open-dispute.mmd`
- Responsabilidade: levar a negociação para arbitragem e travar o recebível.
- Assinatura: `function openDispute(bytes32 reasonCommitment) external`
- Chamador: comprador ou vendedor (suas smart accounts).
- Estados: `Active` (antes do deadline) ou `Ready` → `Disputed`. Pausa: **bloqueada** (D91).

## Pré-condições

| Nó | Condição | Erro |
| --- | --- | --- |
| C00 | sistema não pausado | `EnforcedPause()` |
| C01 | chamador é comprador ou vendedor | `Unauthorized` |
| C02 | `Active` ou `Ready` | `InvalidState` |
| C03 | em `Active`, só antes do deadline (D92, PROP-24); em `Ready`, a qualquer momento | `DeadlinePassed` |
| C04 | motivo não vazio (HMAC do motivo, D43, D98) | `EmptyCommitment()` |

## Effects e eventos

Grava `disputeOpenedAt`, `disputeOpenedBy`, `disputeReasonCommitment` e `pauseAtDisputeOpen` (o tempo total já
pausado, para o desconto da D94). O recebível não recebe chamada: a trava vem de `isReceivableTransferLocked()`, que
o `ReceivableNFT` consulta em cada transferência e que passa a devolver `true` em `Disputed` (D60). Emite
`DisputeOpened`. Não há chamada externa que mude estado.

## Cenários de ataque e falha

| Cenário | Resultado |
| --- | --- |
| Parte abre disputa só para atrasar a liquidação em `Ready` | possível; o custo é a arbitragem de até 24 dias. O mérito é do árbitro |
| Disputa depois do prazo em `Active`, para fugir do reembolso | `DeadlinePassed` (D92) |
| Segunda disputa na mesma negociação | `InvalidState` (já está `Disputed`) |
| Detentor do NFT (não parte) tenta abrir disputa | `Unauthorized`: quem disputa é quem negociou |

## Testes

Abrir em `Active` e em `Ready`; `test_RevertWhen_DisputeAfterDeadlineInActive`; `test_RevertWhen_DisputeByHolder`;
recebível travado logo depois; `pauseAtDisputeOpen` gravado com pausa anterior.

## Origem dos requisitos

| Nó | Regra | Origem | Status |
| --- | --- | --- | --- |
| C01 | comprador ou vendedor | D14 | APPROVED |
| C03 | em `Active`, só antes do deadline | D92 (PROP-24) | APPROVED |
| C04 | motivo não vazio | D98 | APPROVED |
| E03 | fotografia do tempo pausado | D94 | APPROVED |
| — | detentor (não parte) não abre disputa | D100 | APPROVED |
