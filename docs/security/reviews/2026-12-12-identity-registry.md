# Revisão de segurança do diff: IdentityRegistry (smart-escrow-contracts#3)

| Item | Valor |
| --- | --- |
| Repositório e branch | `smart-escrow-contracts`, `feat/identity-registry` (a partir de `5bdfb13`) |
| Issue | #3, `[ADR-0001] - IdentityRegistry` (marco M1 Fundação) |
| Método | `differential-review`: triagem por risco, leitura de todo o diff, modelo de atacante por função, provas em teste |
| Revisor | Claude, numa etapa separada da implementação; aprovação humana no PR |
| Confiança | alta: um contrato pequeno, sem custódia de valor, com 100% de linhas e branches cobertos |

## Triagem

| Arquivo | Risco | Motivo |
| --- | --- | --- |
| `src/IdentityRegistry.sol` | **alto** | controle de acesso, upgrade UUPS e um dado lido por toda cessão e liquidação |
| `src/interfaces/IIdentityRegistry.sol` | médio | novo erro `EnforcedPause` na ABI |
| `foundry.toml` | baixo | `dynamic_test_linking = false` (infra do Slither) |
| `test/**` | baixo | testes e árvores BTT |

## Modelo de atacante

| Atacante | Objetivo | Por que não consegue | Prova |
| --- | --- | --- | --- |
| Qualquer conta | dar KYC a si mesma para receber um recebível | `setKyc` é `restricted` ao `KYC_REGISTRAR` | `test_RevertWhen_CallerLacksKycRegistrarRole` |
| `KYC_REGISTRAR` com atraso de execução | agir direto | o `AccessManager` exige operação agendada | `test_RevertWhen_RegistrarHasExecutionDelay` |
| `KYC_REGISTRAR` | trocar o código do registry | `upgradeToAndCall` fica no `ADMIN_ROLE` (Timelock) | `test_RevertWhen_UpgradeByKycRegistrar` |
| Front-runner no deploy | inicializar o proxy ou a implementação antes da plataforma | proxy inicializado no próprio constructor; implementação com `_disableInitializers` | `test_RevertWhen_InitializeOnImplementation`, `test_RevertWhen_InitializeTwice` |
| Deploy com erro | deixar `setKyc` aberto por falta do mapeamento de papel | sem mapeamento, a função cai no `ADMIN_ROLE` (falha fechada) | `test_UnmappedFunction_DefaultsToAdminOnly` |
| Deploy com erro | `FACTORY` previsto errado | `setKyc` reverte (retorno vazio não decodifica); `revokeKyc` continua | `test_FactoryWithoutCode_RegisterFailsClosedRevokeWorks` |
| Incidente | impedir a revogação durante a pausa | `revokeKyc` não lê a pausa (D91) | `test_GivenSystemPaused` (revokeKyc) |

## Achados

| Id | Severidade | Achado | Destino |
| --- | --- | --- | --- |
| I-01 | Informativa | Falha fechada se o deploy não mapear `setKyc` e `revokeKyc` ao `KYC_REGISTRAR`: o signer fica sem acesso e nada abre | provado em teste; o mapeamento é conferido no deploy (#12) |
| I-02 | Informativa | `FACTORY` é imutável e previsto no deploy. Um endereço errado bloqueia o registro, mas não a revogação | provado em teste; a verificação pós-deploy confere o endereço (#12) |
| I-03 | Informativa | `block.timestamp` na regra de expiração (Slither `timestamp`, forge-lint `block-timestamp`). A margem do validador é de segundos e a validade é de dias | justificado na linha, com supressão pontual |
| I-04 | Informativa | `reentrancy-events` (forge-lint): as chamadas antes do evento são o `AccessManager` e `FACTORY.paused()` (STATICCALL) | justificado na linha |
| I-05 | Informativa | A checagem automática de storage layout entre versões (`openzeppelin-foundry-upgrades`, `validateUpgrade`) ainda não está configurada; hoje o slot é fixado por teste | antes do primeiro upgrade real (#12) |
| I-06 | Informativa | `bulloak check` não rodou: o sandbox não tem `cargo`. As árvores `.tree` estão escritas, e os testes seguem a estrutura delas | instalar o bulloak na imagem do sandbox e no CI |

Nenhum achado alto, médio ou baixo pendente.

## Divergências do LLD (D162)

- **Construtor e inicialização:** o catálogo de funções dizia `initialize(accessManager, factory)`. O fluxo de deploy, mais recente, já previa `FACTORY` imutável no constructor (PROP-22) e `initialize(accessManager)`. Valeu o deploy, e o catálogo foi corrigido.
- **`EnforcedPause()` na `IIdentityRegistry`:** o registry não herda `Pausable`, então o erro foi declarado na interface, com o mesmo seletor do OpenZeppelin.
- **`InvalidAccount` também no constructor e no `initialize`**, para endereço nulo.

## Gates (sandbox)

| Gate | Resultado |
| --- | --- |
| `forge fmt --check`, `forge lint --deny warnings` | PASS |
| `FOUNDRY_PROFILE=ci forge test` | 53 passaram, 0 falharam |
| `forge coverage` (`src/IdentityRegistry.sol`) | 100% de linhas, statements, branches e funções |
| `slither --fail-low` | PASS; restam os informativos `assembly` (slot ERC-7201, padrão do OpenZeppelin) e de nomenclatura |
