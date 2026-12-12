# Upgrade de contratos

- ID: SC-GOVERNANCE-UPGRADE
- Status: PROPOSED
- Referências: D8, D20, D21, D41, D45, D72, D73, D82, D96, D97; ADR 0002, ADR 0007; T30, T34, T35
- Diagrama: `upgrade.mmd`
- Responsabilidade: trocar o código de um contrato sem perder o estado e sem dar a ninguém um atalho para fazê-lo.

## Dois tipos de proxy, um caminho de governança

| Alvo | Mecanismo | Quem autoriza on-chain | Alcance |
| --- | --- | --- | --- |
| `Escrow` (implementação do Beacon de um grupo) | `beaconOf(groupId).upgradeTo(novaImpl)` | `owner` de cada Beacon = Timelock (D20, PROP-36) | as negociações **daquele grupo**, abertas inclusive; os outros grupos não mudam (D122) |
| `EscrowFactory`, `ReceivableNFT`, `BrlToken`, `IdentityRegistry`, `AuditAnchor` | `upgradeToAndCall(novaImpl, dados)` no próprio proxy (UUPS) | `_authorizeUpgrade` com `restricted`: Timelock com `ADMIN_ROLE` | só o contrato atualizado |

Nos dois casos a chamada parte do Timelock, numa operação que o Safe (2 de 3) agendou, que ficou pública por 48 h e
que o próprio Safe executou (D97). Nenhuma conta, nem o bootstrap do deploy (D96), tem outro caminho.

## Etapas

| Etapa | Onde | Controle |
| --- | --- | --- |
| C01 | off-chain | duas aprovações e CODEOWNERS na mudança (D45) |
| C02 | off-chain | checagem de storage layout: namespaces ERC-7201, campo novo só no fim, nada removido nem reordenado (D72) |
| C03 | off-chain | testes, invariantes e revisão de segurança na versão nova |
| I01 | on-chain | implantar a implementação; o constructor chama `_disableInitializers()` |
| I02, V01 | on-chain | `schedule` no Timelock pelo Safe; `CallScheduled` dispara alerta no SOC |
| C04 | on-chain | durante as 48 h, o Safe pode cancelar |
| I04 | on-chain | `execute` pelo Safe, depois de maduro |
| I05–E01 | on-chain | Beacon: só o dono; a implementação precisa ter código |
| I06–E02 | on-chain | UUPS: `_authorizeUpgrade` restrito; `proxiableUUID` confere o slot ERC-1967 |
| I08 | on-chain | migração opcional por `reinitializer(versão + 1)`, na mesma tx: se falhar, o upgrade inteiro reverte |

## Emergência

Não existe upgrade rápido, de propósito: seria o atalho perfeito para um atacante. Num incidente, o Safe **pausa na
hora** (D41) e a correção segue o caminho normal de 48 h. Enquanto isso, o `refund` e a retirada de devoluções
continuam funcionando.

## Riscos

| Risco | Controle |
| --- | --- |
| Dois de três signatários comprometidos agendam um upgrade malicioso (T30) | 48 h públicas; alerta no SOC; o terceiro signatário e as partes têm tempo de reagir (reembolso de negociações com prazo vencido) |
| Upgrade do Beacon com bug afeta as negociações abertas do grupo | testes e invariantes na versão nova; checagem de layout; o defeito fica restrito ao grupo (D122); reverter com outro upgrade (também 48 h). Alternativa sem tocar nas abertas: criar um grupo novo e torná-lo ativo (`governance/escrow-groups`) |
| Implementação nova inicializável por terceiros | `_disableInitializers()` no constructor; teste obrigatório |
| Dependência maliciosa na versão nova (T34) | SBOM e SCA (D30) na build que gera a implementação |

## Testes

Upgrade do Beacon preservando o estado de uma negociação aberta em cada estado; upgrade UUPS com e sem
reinitializer; `upgradeTo` por conta que não é o Timelock reverte; execução antes de 48 h reverte; checagem de
storage layout no CI.

## Origem dos requisitos

| Regra | Origem | Status |
| --- | --- | --- |
| Safe + Timelock de 48 h | D8, D41 | APPROVED |
| Beacon com dono Timelock | D20 | APPROVED |
| UUPS sob o mesmo Timelock | D21, D73, D82 | APPROVED |
| só o Safe executa | D97 | APPROVED |
| duas aprovações e CODEOWNERS | D45 | APPROVED |
| storage em ERC-7201 | D72 | APPROVED |
| migração por `reinitializer` na mesma tx | D102 | APPROVED |
