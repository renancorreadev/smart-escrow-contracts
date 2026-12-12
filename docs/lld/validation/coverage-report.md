# Cobertura do LLD

> Data: 2026-12-12. Status do LLD: **PROPOSED** (nenhum artefato marcado APPROVED como um todo; as regras
> individuais aprovadas estão nas tabelas "Origem dos requisitos" de cada especificação, com a decisão D-nn).
> Nenhuma linha de Solidity foi escrita nesta etapa.

## Funções cobertas

| Contrato | Função | Fluxo | Especificação | Status | Testes previstos | Pendências |
| --- | --- | --- | --- | --- | --- | --- |
| (topologia) | deploy + `DeploymentBootstrap` | `flows/deploy/deploy.mmd` | `deploy.md` | PROPOSED | 7 | OPEN-01; confirmar o `minSetback` (D118) |
| EscrowFactory | `createGroup`, `setActiveGroup` | `governance/escrow-groups.mmd` | `escrow-groups.md` | PROPOSED | 8 + I-C19 | — |
| EscrowFactory | `setSettlementHold` | `governance/set-settlement-hold.mmd` | `escrow-groups.md` | PROPOSED | 3 | — |
| Escrow | `reversePayment` | `escrow/reverse-payment.mmd` | `reverse-payment.md` | PROPOSED | 7 + I-C18 | P34 (simulador e signer) |
| EscrowFactory | `createEscrow` | `escrow-factory/create-escrow.mmd` | `create-escrow.md` | PROPOSED | 18 reverts + sucesso + fuzz | OPEN-21 (gás P-256) |
| EscrowFactory | `revokeVoucher` | `escrow-factory/revoke-voucher.mmd` | `revoke-voucher.md` | PROPOSED | 5 | — |
| EscrowFactory | `pause`, `unpause` | `governance/pause.mmd`, `unpause.mmd` | `pause-unpause.md` | PROPOSED | 5 | — |
| EscrowFactory | `setFeeBps`, `setDeliveryAssetAllowed` | `governance/set-fee.mmd`, `set-asset.mmd` | `set-fee-and-asset.md` | PROPOSED | 5 | — |
| Beacon + UUPS | upgrade | `governance/upgrade.mmd` | `upgrade.md` | PROPOSED | 5 + checagem de layout no CI | — |
| Escrow | `initialize` | `escrow/initialize.mmd` | `initialize.md` | PROPOSED | 5 | — |
| Escrow | `fundPayment` | `escrow/fund-payment.mmd` | `fund-payment.md` | PROPOSED | 9 reverts + invariantes | — |
| Escrow | `depositDelivery` | `escrow/deposit-delivery.mmd` | `deposit-delivery.md` | PROPOSED | 10 reverts + fuzz | — |
| Escrow | `attest` | `escrow/attest.mmd` | `attest.md` | PROPOSED | 9 reverts + fuzz | — |
| Escrow | `settle` | `escrow/settle.mmd` | `settle.md` | PROPOSED | 2 caminhos × 3 tipos de entrega + fuzz + 3 de carência | — |
| Escrow | `releaseHeldPayment` | `escrow/release-held-payment.mmd` | `release-held-payment.md` | PROPOSED | 5 | P14 (prazo de regularização, compliance) |
| Escrow | `openDispute` | `escrow/open-dispute.mmd` | `open-dispute.md` | PROPOSED | 5 | — |
| Escrow | `resolveDispute` | `escrow/resolve-dispute.mmd` | `resolve-dispute.md` | PROPOSED | 8 reverts + 2 desfechos | — |
| Escrow | `reassignArbiter` | `escrow/reassign-arbiter.mmd` | `reassign-arbiter.md` | PROPOSED | 5 | — |
| Escrow | `refund` | `escrow/refund.mmd` | `refund.md` | PROPOSED | 10 | — |
| Escrow | `withdrawReturnedDelivery` | `escrow/withdraw-returned-delivery.mmd` | `withdraw-returned-delivery.md` | PROPOSED | 6 | — |
| BrlToken | `mint`, `burn`, transferências | `brl-token/brl-token.mmd` | `brl-token.md` | PROPOSED | 5 + I-C14 | — |
| ReceivableNFT | `mint`, `burn`, 3 rotas de transferência | `receivable-nft/receivable-nft.mmd` | `receivable-nft.md` | PROPOSED | 3 rotas × KYC × trava × pausa + fuzz | — |
| IdentityRegistry | `setKyc`, `revokeKyc` | `identity-registry/identity-registry.mmd` | `identity-registry.md` | PROPOSED | 5 | — |
| AuditAnchor | `anchor` | `audit-anchor/anchor.mmd` | `anchor.md` | PROPOSED | 5 | — |
| EscrowPaymaster | `validatePaymasterUserOp`, `postOp`, administração | `paymaster/escrow-paymaster.mmd` | `escrow-paymaster.md` | PROPOSED | 6 + testes com `EntryPoint` real | versão do `EntryPoint` e bundler (configuração); `maxCostPerOp` |

## Funções não cobertas

| Contrato | Função | Motivo |
| --- | --- | --- |
| Smart account (Safe + módulos, D107) | todas | contratos de terceiros auditados, sem modificação; a análise está em `smart-account-options.md` |
| Funções `view` | `predictEscrowAddress`, `isEscrow`, `arbitrationEndsAt`, `isReceivableTransferLocked`, `totalPausedDuration` e outras | sem efeito de estado; fórmulas e regras estão nos catálogos (`storage.md`, `functions.md`) |
| Herdadas sem alteração | `AccessManager`, `TimelockController`, `UpgradeableBeacon`, `Safe` | contratos de terceiros sem modificação; o uso está nos fluxos de deploy e governança |

## Validação executada

| Ferramenta | Comando | Resultado | Observação |
| --- | --- | --- | --- |
| Parser Mermaid (`validate.mjs` do smart-escrow) | job `documentacao` do CI deste repositório (`reusable-docs`, D164); no sandbox, `make contracts-docs-check` no smart-escrow | **PASS** em 2026-12-12, já neste repositório: 29 PASS, 0 FAIL, incluindo os fluxos novos da P27 e da P28 | antes da mudança de repositório, os fluxos novos tinham ficado NOT RUN |
| Structurizr CLI | — | **NOT RUN** nesta etapa | o modelo C4 não mudou durante o LLD |
| Compilação, testes, Slither | — | **NOT RUN** | não há código: esta etapa é só de design |

PASS do Mermaid só prova que o diagrama é válido. **Não** prova correção de segurança nem de implementação.

## Decisões que exigem aprovação ou verificação

| ID | Assunto | Quando resolver |
| --- | --- | --- |
| ~~OPEN-01~~ | resolvida pela D139 | — |
| ~~OPEN-21~~ | resolvida pela D138 (P-256 conferido no Besu e no Anvil) | — |
| — | Bundler compatível com o EntryPoint v0.7.0; relatórios de auditoria dos módulos do Safe | etapa do paymaster |
| — | `maxCostPerOp` do paymaster e validade da assinatura de patrocínio | depois de medir o gás real |
| ~~D118~~ | `minSetback` confirmado: 5 dias no OpenZeppelin v5.7.0, preso por teste de regressão | — |
| D137 | Texto do aceite dos termos sobre envio antes da carência | revisão jurídica antes de produção |
| P14 | Prazo e rito de regularização de KYC em `PaymentHeld` | compliance |
| P24 | Retenção de dados por coleção | compliance |

## Ordem de implementação recomendada

A ordem segue as dependências entre contratos e começa pelo que tem menos dependências e mais impacto em
segurança. Cada passo só termina com testes, invariantes e Slither verdes.

1. **Base de engenharia:** `CLAUDE.md`, Foundry, versões fixadas (resolve OPEN-01, OPEN-21 e confirma D103),
   Makefile e CI. Skills `solidity-configuration` e `solidity-ci-cd`.
2. **Tipos e interfaces:** `Voucher`, `Counterpart`, enums, `IEscrow`, `IEscrowFactory`, `IReceivableNFT`,
   `IIdentityRegistry`, `IBrlToken`, `IAuditAnchor`, com os erros e eventos dos catálogos.
3. **`IdentityRegistry`** e **`AuditAnchor`**: menores, sem dependência de outros contratos nossos além da pausa.
4. **`BrlToken`**: a trava de circulação no `_update` e o teste de que nenhuma rota circula.
5. **`ReceivableNFT`**: as três rotas de transferência, KYC e trava (com um `Escrow` de teste).
6. **`Escrow`**: na ordem `initialize` → `fundPayment` → `depositDelivery` → `attest` → `settle` (com carência) →
   `releaseHeldPayment` → `openDispute` → `resolveDispute` → `reassignArbiter` → `refund` → `reversePayment` →
   `withdrawReturnedDelivery`, com a suíte de invariantes crescendo a cada função.
7. **`EscrowFactory`**: voucher EIP-712 com `groupId`, aceite ERC-1271, grupos e CREATE2 por grupo, pausa com
   relógio acumulado, taxa, carência e allowlist.
8. **`DeploymentBootstrap`** e o script de deploy: endereços previstos, verificações finais, teste no Anvil.
9. **Governança de ponta a ponta no Anvil**: Safe → Timelock → upgrade do Beacon e de um UUPS; pausa e despausa;
   `grantDelay`.
10. **`EscrowPaymaster`** e integração com Safe (módulo ERC-4337, passkey e recuperação), bundler local e
    `EntryPoint` da versão fixada.
11. **Revisão de segurança independente** (skill `solidity-audit`), em etapa separada da implementação.
