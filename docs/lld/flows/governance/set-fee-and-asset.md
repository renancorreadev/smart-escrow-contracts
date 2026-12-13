# EscrowFactory.setFeeBps e EscrowFactory.setDeliveryAssetAllowed

- IDs: SC-ESCROWFACTORY-SETFEEBPS, SC-ESCROWFACTORY-SETDELIVERYASSETALLOWED
- Status: IMPLEMENTED (issue #7; testes em `test/integration/concrete/escrow-factory/settings/`). Ao remover um ativo,
  o argumento `standard` é ignorado e o contrato grava `None`; o evento sai com `None`
- Referências: D17, D47, D63, D64, D69, D91; ADR 0007; T26, T27; I-C3
- Diagramas: `set-fee.mmd`, `set-asset.mmd`
- Chamador: o Timelock, em operação agendada pelo Safe, pública por 48 h e executada pelo Safe (D97).
- Pausa: **liberadas** (D91): a governança pode ajustar regras durante um incidente.

## setFeeBps(uint16 newFeeBps)

| Nó | Regra | Erro |
| --- | --- | --- |
| C01 | só o Timelock (`ADMIN_ROLE`) | `AccessManagedUnauthorized` |
| C02 | `newFeeBps <= MAX_FEE_BPS` (100, constante, D69) | `FeeAboveMax` |

Grava a taxa e emite `FeeUpdated(old, new)`. Como a taxa é fotografada na criação (D64), a mudança só vale para
negociações criadas depois. Com teto = taxa inicial = 1%, a governança só consegue **baixar** a taxa; subir exige
nova implementação, que também passa pelo timelock.

## setDeliveryAssetAllowed(address asset, AssetStandard standard, bool allowed)

| Nó | Regra | Erro |
| --- | --- | --- |
| C01 | só o Timelock | `AccessManagedUnauthorized` |
| C02 | `asset` não nulo, diferente do `BrlToken` e com código | `InvalidAsset(asset)` (proposta) |
| C04 | ao permitir, padrão ERC-20 ou ERC-721 (D63) | `InvalidStandard(standard)` (proposta) |

Permitir grava o padrão; remover grava `None`. **Remover um ativo não afeta negociações abertas**: cada `Escrow`
guarda o próprio ativo na inicialização, e `settle`, `refund` e `withdrawReturnedDelivery` continuam funcionando.

**A allowlist não garante o comportamento do token** (T26): antes de incluir um ativo, a governança precisa da
análise de integração do token (taxa na transferência, rebase, lista de bloqueio, pausa do emissor). As checagens
de saldo no depósito (D47) são a segunda barreira.

## Testes

Taxa no teto (passa) e acima (reverte); taxa nova não muda negociação aberta; remover ativo não trava liquidação
nem reembolso de negociação aberta; `BrlToken` como ativo de entrega reverte; chamada fora do Timelock reverte.

## Origem dos requisitos

| Regra | Origem | Status |
| --- | --- | --- |
| taxa via timelock com teto fixo | D17, D69 | APPROVED |
| taxa fotografada na criação | D64 | APPROVED |
| allowlist de ERC-20 e ERC-721 | D47, D63 | APPROVED |
| ativo com código, não nulo e diferente do BRL | D102 | APPROVED |
