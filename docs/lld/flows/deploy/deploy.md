# Deploy da topologia

- ID: SC-DEPLOY-TOPOLOGY
- Status: PROPOSED
- Referências: D8, D9, D20, D21, D22, D39, D41, D62, D65, D68, D69, D73, D80, D82, D93, D118, D122, D133, D135;
  ADR 0002, ADR 0007, ADR 0018, ADR 0019; T25, T30, T49
- Diagrama: `deploy.mmd`
- Responsabilidade: implantar todos os contratos próprios, ligar os endereços imutáveis, configurar papéis e
  entregar a governança ao Safe + Timelock, sem deixar nenhum poder com a conta de deploy.
- Executor: script `forge script` com uma **conta de deploy dedicada**, usada só para isso (D93).
- Rede: só o laboratório (Anvil, chain id 31337). Nada de rede real sem autorização explícita.

## Pré-condições

| Nó | Condição | Falha |
| --- | --- | --- |
| C00 | conta de deploy dedicada, com o nonce esperado (nenhuma tx anterior) | aborta: os endereços previstos estariam errados |
| C01 | Safe implantado no Anvil, 2 de 3 (D9) | aborta |

## Ordem de criação (nonce → contrato)

| Nonce | Contrato | Imutáveis recebidos | Inicialização |
| --- | --- | --- | --- |
| n0 | `AccessManager` | — | `initialAdmin` = endereço **previsto** do bootstrap (n13); a conta de deploy nunca é admin (D96) |
| n1 | `TimelockController` | — | atraso 48 h; proposer e executor = Safe (D97); admin = `address(0)` |
| n2, n3 | `IdentityRegistry` impl + proxy | `FACTORY` (previsto, n12) | `initialize(accessManager)` |
| n4, n5 | `ReceivableNFT` impl + proxy | `FACTORY`, `IDENTITY_REGISTRY` | `initialize(accessManager)` |
| n6, n7 | `BrlToken` impl + proxy | `FACTORY` | `initialize(accessManager)`: nome e símbolo `BRL`, 6 casas |
| n8, n9 | `AuditAnchor` impl + proxy | — | `initialize(accessManager)` |
| n10 | `Escrow` impl | `FACTORY`, `ACCESS_MANAGER`, `BRL_TOKEN`, `RECEIVABLE_NFT`, `IDENTITY_REGISTRY`, `TIMELOCK` | `_disableInitializers()` no constructor |
| n11, n12 | `EscrowFactory` impl + proxy | `RECEIVABLE_NFT`, `IDENTITY_REGISTRY`, `BRL_TOKEN`, `TIMELOCK` | `initialize(accessManager, escrowImpl, feeBps = 100, settlementHold = 5 days)`: cria o **grupo 1** com `new UpgradeableBeacon(escrowImpl, TIMELOCK)`, torna-o ativo (D122) e **nasce pausada** (D118) |
| n13 | `DeploymentBootstrap` | todos os endereços e a tabela de papéis | **tudo no constructor, numa única tx**: registra as funções, concede os papéis, dá `ADMIN_ROLE` ao Timelock e renuncia ao próprio admin (D96). Depois disso, o contrato não tem poder nenhum |

Toda implementação UUPS também chama `_disableInitializers()` no constructor. A ordem acima é a referência do
script: mudar a ordem muda os endereços.

## Papéis (D22, D39, D62, D80)

| Alvo | Funções | Papel |
| --- | --- | --- |
| `EscrowFactory` | `revokeVoucher` | `TERMS_APPROVER` |
| `EscrowFactory` | `pause` | `PAUSER` |
| `EscrowFactory` | `unpause`, `setFeeBps`, `setDeliveryAssetAllowed`, `createGroup`, `setActiveGroup`, `setSettlementHold`, `upgradeToAndCall` | `ADMIN_ROLE` (Timelock) |
| `IdentityRegistry` | `setKyc`, `revokeKyc` | `KYC_REGISTRAR` |
| `IdentityRegistry`, `ReceivableNFT`, `BrlToken`, `AuditAnchor` | `upgradeToAndCall` | `ADMIN_ROLE` |
| `AuditAnchor` | `anchor` | `AUDIT_ANCHOR` |

**Administração dos papéis operacionais (D101):** o bootstrap concede primeiro os papéis iniciais (com efeito
imediato) e só depois configura, para cada papel operacional (`BRL_MINTER`, `ATTESTOR`, `SETTLER`,
`TERMS_APPROVER`, `KYC_REGISTRAR`, `AUDIT_ANCHOR`, `ARBITER`, `PAYMENT_REVERSER`), `setRoleAdmin(papel, ROLE_ADMIN_SAFE)` e
`setGrantDelay(papel, 48 h)`. O Safe recebe `ROLE_ADMIN_SAFE`: revoga na hora e concede com 48 h. Se a ordem fosse a
inversa, os papéis iniciais só valeriam 48 h depois do deploy.

**Ativação (D118, substitui a D103):** a factory **nasce pausada**. No `AccessManager` 5.x, mudanças de
`grantDelay` só passam a valer depois do `minSetback` (5 dias por padrão, a conferir na versão fixada). Por isso,
o unpause só é agendado no Timelock depois que o **script de verificação on-chain** passar: `grantDelay` efetivo
de 48 h em cada papel operacional, papéis e admins conforme a tabela, conta de deploy e bootstrap sem poder. O
unpause leva mais 48 h. Nenhuma negociação existe enquanto a concessão imediata ainda é possível.

Concessões com atraso de execução **zero**: `BRL_MINTER`, `ATTESTOR`, `SETTLER`, `TERMS_APPROVER`,
`KYC_REGISTRAR`, `AUDIT_ANCHOR`, `PAYMENT_REVERSER` (um endereço do signer para cada papel); `ARBITER` (carteiras dos árbitros);
`PAUSER` e `GUARDIAN` (Safe). As funções do `Escrow` não são registradas no `AccessManager`: o `Escrow` consulta
`hasRole` direto (D62).

## Verificações finais (o script aborta se alguma falhar)

| Nó | Verificação | Ameaça |
| --- | --- | --- |
| C02 | cada endereço criado = endereço previsto | imutáveis apontando para contrato errado |
| C03 | bootstrap e conta de deploy sem nenhum papel; Timelock com `ADMIN_ROLE` | poder administrativo no lugar errado |
| C04 | `activeGroupId() == 1`, `beaconOf(1).owner() == Timelock` e `beaconOf(1).implementation() == escrowImpl` | upgrade sem atraso (T30) |
| C05 | `initialize` chamado em cada implementação reverte com `InvalidInitialization()` | takeover da implementação (T25) |
| C06 | `feeBps() == 100`, `MAX_FEE_BPS == 100`, `settlementHold() == 5 days`, **`paused() == true`** (D118) | configuração inicial errada; ativação antes da hora (T49) |

**Depois do deploy (D118):** o script de verificação de papéis roda de novo depois do `minSetback`; só com ele PASS
o Safe propõe o `unpause` ao Timelock.

## Cenários de falha e recuperação

- Qualquer falha **depois** de transações já mineradas deixa contratos órfãos no Anvil. A recuperação é rodar de
  novo numa rede limpa (reiniciar o Anvil). Para redes não descartáveis, o script precisa ser revisto antes (fora do
  escopo do laboratório).
- Entre n0 e n13, o admin do `AccessManager` é um endereço onde ainda não existe contrato: ninguém consegue usá-lo.
  Em n13, o bootstrap configura tudo e renuncia na mesma tx. Se o constructor falhar, nenhum papel é concedido e o
  deploy é refeito numa rede limpa.

## Testes

- `test_Deploy_AddressesMatchPrediction`, `test_Deploy_DeployerHasNoRoles`, `test_Deploy_BootstrapRenounced`,
  `test_Deploy_FirstGroupBeaconOwnedByTimelock`, `test_Deploy_ImplementationsCannotBeInitialized`,
  `test_Deploy_InitialConfig`, `test_Deploy_FactoryStartsPaused`.
- Teste de fork do script no Anvil antes de qualquer `--broadcast`.

## Fora deste fluxo

Safe (pré-requisito), `EntryPoint`, smart accounts e `EscrowPaymaster` (dependem da OPEN-24) e o registro no
Explorer do Andromeda.

## Origem dos requisitos

| Nó | Regra | Origem | Status |
| --- | --- | --- | --- |
| S01, C02 | endereços previstos pelo nonce e conferidos | D93 | APPROVED |
| I02 | timelock de 48 h, Safe como proposer | D8, D41 | APPROVED |
| I07 | `_disableInitializers` na implementação do `Escrow` | ADR 0002 | APPROVED |
| I08 | Beacon do grupo 1 criado pela factory, dono Timelock | D20, D122, D136 (PROP-36) | APPROVED |
| I09 | `feeBps` inicial 100; carência inicial 5 dias | D65, D133 | APPROVED |
| I09, C06 | factory nasce pausada | D118 | APPROVED |
| I11 | atraso zero nos papéis operacionais | D62 | APPROVED |
| I01, I10–I13 | bootstrap como único admin inicial; configura e renuncia numa tx | D96 | APPROVED |
| I02 | executor do timelock = Safe | D97 | APPROVED |
