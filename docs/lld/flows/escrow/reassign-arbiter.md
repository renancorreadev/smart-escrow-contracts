# Escrow.reassignArbiter

- ID: SC-ESCROW-REASSIGNARBITER
- Status: IMPLEMENTED (`src/Escrow.sol`, issue #9); revisão em `../../../security/reviews/2026-12-13-escrow-dispute-refund.md`
- Referências: D41, D56, D67, D71, D91, D92, D95, D97; ADR 0007
- Diagrama: `reassign-arbiter.mmd`
- Responsabilidade: trocar o árbitro de uma disputa aberta quando o original foi revogado, sem reiniciar o prazo.
- Assinatura: `function reassignArbiter(address newArbiter) external`
- Chamador: o Timelock (imutável na implementação, D92). A operação é agendada pelo Safe, fica pública 48 h e é
  executada pelo Safe (D97).
- Estados: `Disputed` → `Disputed`. Pausa: **liberada** (D91): a troca pode ser preparada durante um incidente.

## Pré-condições

| Nó | Condição | Erro |
| --- | --- | --- |
| C01 | `msg.sender == TIMELOCK` | `Unauthorized` |
| C02 | `state == Disputed` | `InvalidState` |
| C03 | substituto não nulo, fora das partes e diferente do atual (D95) | `InvalidArbiter` |
| C04 | substituto com `ARBITER`, atraso zero | `InvalidArbiter` |

## Effects e eventos

Troca `arbiter` e emite `ArbiterReassigned`. **`disputeOpenedAt` não muda**: o substituto decide no prazo que
restava (D71). Se os 24 dias vencerem antes da troca valer (o timelock leva 48 h), vale o `refund`.

## Cenários

| Cenário | Resultado |
| --- | --- |
| Governança troca um árbitro honesto (que ainda tem o papel) | possível, mas a troca fica pública 48 h antes de valer e gera alerta |
| Troca proposta faltando menos de 48 h para o fim do prazo | a disputa vence antes; reembolso |
| Substituto é uma das partes | `InvalidArbiter` |

## Testes

Troca válida; cada revert; `test_ReassignArbiter_DoesNotResetDeadline`; chamada direta por conta que não é o
Timelock.

## Origem dos requisitos

| Nó | Regra | Origem | Status |
| --- | --- | --- | --- |
| C01 | só o Timelock | D71, D92 | APPROVED |
| C03 | substituto fora das partes | D95 | APPROVED |
| E01 | prazo não reinicia | D71 | APPROVED |
| C03 | substituto diferente do atual | D106 | APPROVED |
