# Revisão de segurança do diff: AuditAnchor (issue #4)

| Item | Valor |
| --- | --- |
| Repositório e branch | `smart-escrow-contracts`, `feat/audit-anchor` (a partir de `a3b4cbf`) |
| Issue | #4, `[ADR-0006] - AuditAnchor` (marco M1 Fundação) |
| Método | `differential-review`: triagem por risco, leitura de todo o diff, modelo de atacante por função, provas em teste; teste de mutação manual das invariantes |
| Revisor | Claude, numa etapa separada da implementação; aprovação humana no PR |
| Confiança | alta: contrato pequeno, sem custódia de valor, 100% de linhas e branches cobertos e invariantes validadas por mutação |

## Triagem

| Arquivo | Risco | Motivo |
| --- | --- | --- |
| `src/AuditAnchor.sol` | **alto** | controle de acesso, upgrade UUPS e a prova on-chain de que a auditoria não foi reescrita (ADR 0006) |
| `src/interfaces/IAuditAnchor.sol` | baixo | novo erro `InvalidAccount` |
| `test/**`, `docs/lld/**` | baixo | testes, árvore BTT e LLD |

## Modelo de atacante

| Atacante | Objetivo | Por que não consegue | Prova |
| --- | --- | --- | --- |
| Qualquer conta | ancorar raiz falsa | `anchor` é `restricted` ao `AUDIT_ANCHOR` | `test_RevertWhen_CallerLacksAuditAnchorRole` |
| `AUDIT_ANCHOR` legítimo com bug | reescrever uma faixa já ancorada | a faixa seguinte precisa começar em `lastToSeq + 1`; repetir ou voltar reverte | `test_RevertWhen_AnchorRepeated`, `invariant_RootsNeverChange` |
| `AUDIT_ANCHOR` comprometido | esgotar a sequência com um salto até `type(uint64).max` | cada lote avança no máximo 1.000.000 eventos (OPEN-32) | `test_RevertWhen_JumpToMaxSeq` |
| `AUDIT_ANCHOR` legítimo com bug | deixar um buraco na sequência | `fromSeq` diferente de `lastToSeq + 1` reverte | `test_RevertWhen_AnchorGap`, `invariant_RangesContiguousWithoutGapOrOverlap` |
| `AUDIT_ANCHOR` | trocar o código | `upgradeToAndCall` fica no `ADMIN_ROLE` (Timelock) | `test_RevertWhen_UpgradeByAnchorer` |
| Front-runner no deploy | inicializar antes da plataforma | proxy inicializado no próprio constructor; implementação com `_disableInitializers` | `test_RevertWhen_InitializeOnImplementation`, `test_RevertWhen_InitializeTwice` |
| Incidente | impedir a auditoria durante a pausa | `anchor` não lê a pausa (D91) | `test_GivenSystemPaused` |

**Teste de mutação das invariantes:** com a checagem `fromSeq == lastToSeq + 1` removida do contrato, as três
invariantes falharam (`InvalidAnchorsAlwaysRejected`, `RangesContiguousWithoutGapOrOverlap` e `RootsNeverChange`).
O código foi restaurado e as três voltaram a passar.

## Achados

| Id | Severidade | Achado | Destino |
| --- | --- | --- | --- |
| L-01 | Baixa | Uma chave `AUDIT_ANCHOR` comprometida podia ancorar uma faixa terminando em `type(uint64).max`. O `lastToSeq + 1` seguinte estourava (`Panic(0x11)`) e nenhuma âncora era aceita até um upgrade: negação de serviço da âncora, sem perda nem reescrita de dados | **corrigido** (OPEN-32, opção b, escolhida pelo usuário): no máximo 1.000.000 eventos por lote (`BatchTooLarge`). Esgotar a sequência passou a exigir cerca de 1,8 × 10¹³ transações. Testes `test_RevertWhen_JumpToMaxSeq`, `test_RevertWhen_BatchAboveMaxSize`, `testFuzz_RevertWhen_BatchAboveMaxSize` e um quarto modo inválido no handler; **validados por mutação**: sem a checagem, 3 testes e 2 invariantes falham |
| I-01 | Informativa | O invariante foi escrito, de início, com `revert` dentro do handler, o que seria engolido pelo `fail_on_revert = false` do perfil. Corrigido para uma variável fantasma conferida por invariante própria | corrigido neste PR |
| I-02 | Informativa | `reentrancy-events` (forge-lint): a única chamada antes do evento é a checagem do `AccessManager` | justificado na linha |
| I-03 | Informativa | Uma faixa grande legítima (`toSeq` muito acima do número real de eventos) consome a sequência; o `AuditVerifier` acusa a divergência com a cadeia off-chain | coberto pelo próprio verificador (ADR 0006) |

## Gates (sandbox)

| Gate | Resultado |
| --- | --- |
| `forge fmt --check`, `forge lint --deny warnings` | PASS |
| `FOUNDRY_PROFILE=ci forge test` | 78 testes (as 3 invariantes contam como uma suíte), todos passando |
| `forge coverage` (`src/AuditAnchor.sol`) | 100% de linhas, statements, branches e funções |
| `slither --fail-low` | PASS (só os informativos `assembly` e de nomenclatura) |
| Validação dos diagramas de `docs/` | job `documentacao` do CI |
