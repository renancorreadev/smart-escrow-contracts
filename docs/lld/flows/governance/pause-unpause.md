# EscrowFactory.pause e EscrowFactory.unpause

- IDs: SC-ESCROWFACTORY-PAUSE, SC-ESCROWFACTORY-UNPAUSE
- Status: IMPLEMENTED (issue #7; testes em `test/integration/concrete/escrow-factory/{pause,unpause}/`). A factory
  nasce pausada (D118): `initialize` grava `pausedAt` e pausa; o tempo até o primeiro `unpause` também entra em
  `accumulatedPause`, sem efeito prático, porque nenhuma negociação existe antes
- Referências: D41, D55, D68, D91, D94, D97; ADR 0007; T16; I-C13
- Diagramas: `pause.mmd`, `unpause.mmd`
- Assinaturas: `function pause() external restricted` · `function unpause() external restricted`

## Assimetria proposital

| | `pause` | `unpause` |
| --- | --- | --- |
| Quem | Safe, com `PAUSER` e atraso zero | Timelock (`ADMIN_ROLE`), operação agendada e executada pelo Safe (D97) |
| Atraso | **nenhum** (D41) | **48 h** públicas |
| Efeito | `paused = true`; `pausedAt = now` | soma `now - pausedAt` em `accumulatedPause`; `pausedAt = 0`; `paused = false` |
| Evento | `Paused(account)` | `Unpaused(account)` |

Parar é imediato; voltar a operar é lento e visível. Um atacante que tome o Safe consegue no máximo parar o sistema
(sem mover fundos), e o `refund` continua liberado (D55).

## O que a pausa bloqueia (D91)

Bloqueia `createEscrow`, `fundPayment`, `depositDelivery`, `attest`, `settle`, `releaseHeldPayment`, `openDispute`,
`resolveDispute`, `setKyc` e a transferência do NFT. Libera `refund`, `withdrawReturnedDelivery`, `revokeKyc`,
`revokeVoucher`, `anchor` e as funções de governança.

## Relógio da arbitragem (D94)

`totalPausedDuration() = accumulatedPause + (paused ? now - pausedAt : 0)`. Cada disputa guarda esse valor ao abrir e
desconta a diferença do prazo de 24 dias. Uma pausa de 3 dias empurra todos os prazos de arbitragem em 3 dias.

## Cenários

| Cenário | Resultado |
| --- | --- |
| Pausa por engano (falso positivo) | o sistema fica parado por pelo menos 48 h; risco operacional aceito em troca de não haver despausa rápida |
| Atacante com o Safe pausa e não despausa | negociações paradas; `refund` funciona; as disputas ficam com o relógio congelado |
| Pausa duas vezes | `EnforcedPause` |
| Despausa sem pausa | `ExpectedPause` |
| Despausa por conta que não é o Timelock | `AccessManagedUnauthorized` |

## Testes

`test_Pause_ByPauserImmediately`; `test_RevertWhen_PauseByStranger`; `test_Unpause_OnlyThroughTimelock`;
`test_Unpause_AccumulatesPausedTime`; `test_ArbitrationDeadline_ExtendedByPause`; I-C13 (reembolso durante a pausa).

## Origem dos requisitos

| Regra | Origem | Status |
| --- | --- | --- |
| pausa imediata pelo Safe | D41, D68 | APPROVED |
| despausa via timelock, executada pelo Safe | D41, D97 | APPROVED |
| acumular o tempo pausado | D94 | APPROVED |
| lista do que a pausa bloqueia | D91 | APPROVED |
