# EscrowFactory: grupos de implementação e carência

- ID: SC-ESCROWFACTORY-GROUPS
- Status: IMPLEMENTED (issue #7; testes em `test/integration/concrete/escrow-factory/{groups,settings}/`)
- Referências: D20, D25, D96, D97, D122, D133; ADR 0002, ADR 0016, ADR 0018; T52; I-C19
- Diagramas: `escrow-groups.mmd` (`createGroup`, `setActiveGroup`) e `set-settlement-hold.mmd`
- Responsabilidade: manter um `UpgradeableBeacon` por grupo de negociações (D122), escolher em qual grupo as
  negociações novas nascem e definir a carência das próximas negociações (D133).

## Modelo

| Conceito | Regra |
| --- | --- |
| Grupo | `uint32 groupId` sequencial a partir de 1; cada grupo tem **um** `UpgradeableBeacon`, criado pela própria factory com dono = `TIMELOCK` (PROP-36) |
| Grupo ativo | `activeGroupId`: onde nascem as negociações novas. Trocar o ativo não move nenhuma negociação existente |
| Negociação | presa ao grupo em que nasceu (`groupOf[escrow]`); não existe função para mudar de grupo |
| Versão | a implementação expõe `VERSION()` (constante); upgrade de um grupo = `UpgradeableBeacon.upgradeTo` pelo Timelock, como no fluxo `governance/upgrade`, só que por grupo (PROP-37) |
| Grupo 1 | criado no `initialize` da factory, com a primeira implementação do `Escrow` (fluxo `deploy`) |

## Funções

| Assinatura | Chamador | Pausa | Efeito | Evento |
| --- | --- | --- | --- | --- |
| `createGroup(address implementation) returns (uint32 groupId)` | Timelock (`restricted`) | L | `beacon = new UpgradeableBeacon(implementation, TIMELOCK)`; `beaconOf[++groupCount] = beacon` | `GroupCreated(groupId, beacon, implementation)` |
| `setActiveGroup(uint32 groupId)` | Timelock (`restricted`) | L | `activeGroupId = groupId` | `ActiveGroupChanged(oldGroupId, newGroupId)` |
| `setSettlementHold(uint32 newHold)` | Timelock (`restricted`) | L | `settlementHold = newHold`; vale só para negociações criadas depois (snapshot) | `SettlementHoldUpdated(oldHold, newHold)` |
| `beaconOf(uint32)` · `activeGroupId()` · `groupOf(address)` · `isEscrow(address)` · `settlementHold()` | qualquer | — | views; `isEscrow(a) == (groupOf[a] != 0)` | — |
| `predictEscrowAddress(bytes32 escrowId, uint32 groupId)` | qualquer | — | CREATE2 com o beacon do grupo | — |

## Pré-condições

| Função | Condição | Erro |
| --- | --- | --- |
| `createGroup` | `implementation` com código | `InvalidImplementation(implementation)` |
| `createGroup` | `implementation` declara `FACTORY() == address(this)` (a implementação certa para esta factory) | `InvalidImplementation(implementation)` |
| `createGroup` | `implementation` expõe `VERSION() > 0` (PROP-37). **Acrescentado na implementação:** as implementações do `BrlToken`, do `ReceivableNFT` e do `IdentityRegistry` também expõem `FACTORY()` apontando para esta factory e passariam só com a regra anterior | `InvalidImplementation(implementation)` |
| `setActiveGroup` | `beaconOf[groupId] != 0` | `UnknownGroup(groupId)` |
| `setActiveGroup` | `groupId != activeGroupId` | `GroupAlreadyActive(groupId)` (troca que não troca nada é recusada, como na D106) |
| `setSettlementHold` | `MIN_SETTLEMENT_HOLD <= newHold <= MAX_SETTLEMENT_HOLD` | `InvalidSettlementHold(newHold)` |

## Cenários de ataque e falha

| Cenário | Resultado |
| --- | --- |
| Upgrade com defeito num grupo | só as negociações daquele grupo são afetadas (T52); a governança cria um grupo novo com a implementação corrigida e o torna ativo |
| Factory cria beacon com dono errado | impossível: o dono é o `TIMELOCK` imutável na implementação da factory (PROP-36) |
| Alguém registra um beacon próprio como grupo | não existe função de registro: só a factory cria beacons |
| Implementação de outra factory num grupo | `InvalidImplementation`: o `FACTORY()` imutável da implementação precisa ser esta factory |
| Carência reduzida a zero para liquidar rápido | `InvalidSettlementHold`: mínimo de 1 dia; e a mudança passa pelas 48 h do Timelock |
| Carência alterada com negociações abertas | não muda nada nelas: cada uma fotografou a carência na criação |

## Testes

`test_CreateGroup_DeploysBeaconOwnedByTimelock`, `test_CreateGroup_IncrementsId`,
`test_RevertWhen_CreateGroupWithForeignImplementation`, `test_SetActiveGroup_NewEscrowsUseNewBeacon`,
`test_UpgradeGroup_DoesNotAffectOtherGroups`, `test_RevertWhen_SetActiveGroupUnknown`,
`test_SetSettlementHold_OnlyAffectsNewEscrows`, `test_RevertWhen_SettlementHoldOutOfBounds`, cada função chamada fora
do Timelock reverte; invariante I-C19.

## Origem dos requisitos

| Regra | Origem | Status |
| --- | --- | --- |
| beacon por grupo, negociação presa ao grupo, governança pelo Timelock | D122 | APPROVED |
| carência governável, fotografada na criação | D133 | APPROVED |
| beacons criados pela factory com dono = Timelock | D136 (PROP-36) | APPROVED |
| versão exposta pela implementação; upgrade por grupo pelo fluxo existente | D136 (PROP-37) | APPROVED |
| limites da carência: 1 a 30 dias | D136 (PROP-32) | APPROVED |
