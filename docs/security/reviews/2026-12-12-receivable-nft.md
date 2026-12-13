# Revisão de segurança do diff: ReceivableNFT (issue #6)

| Item | Valor |
| --- | --- |
| Repositório e branch | `smart-escrow-contracts`, `feat/receivable-nft` (a partir de `9ecf3c7`) |
| Issue | #6, `[ADR-0008] - ReceivableNFT` (marco M2 Ativos) |
| Método | `differential-review`: triagem por risco, leitura de todo o diff e das rotas herdadas do `ERC721Upgradeable` 5.7.0, modelo de atacante por função, provas em teste e teste de mutação manual de cada regra |
| Revisor | Claude, numa etapa separada da implementação; aprovação no PR |
| Confiança | alta: 100% de linhas e branches, as três rotas de cessão testadas em cada ramo, invariantes com handler validadas por mutação |

## Triagem

| Arquivo | Risco | Motivo |
| --- | --- | --- |
| `src/ReceivableNFT.sol` | **alto** | quem detém o token recebe o pagamento (D7); cessão indevida desvia dinheiro ou fura o KYC (I-C7, I-C8) |
| `src/interfaces/IReceivableNFT.sol` | baixo | erros `InvalidAccount` e `EnforcedPause` |
| `src/libraries/Constants.sol` | baixo | nome e símbolo (OPEN-33) |
| `test/**`, `docs/lld/**` | baixo | testes, mocks, árvores BTT e LLD |

## Superfície externa conferida

Funções que mudam estado: `mint`, `burn`, `transferFrom`, `safeTransferFrom` (duas variantes), `approve`,
`setApprovalForAll`, `initialize`, `upgradeToAndCall`, `setAuthority`. Todas as mudanças de dono passam pelo `_update`
sobrescrito. As chamadas externas antes da escrita são `view`, em STATICCALL: `FACTORY.isEscrow`, `FACTORY.paused`,
`IEscrow.escrowId`, `IEscrow.isReceivableTransferLocked` e `IDENTITY_REGISTRY.isVerified`. A única chamada externa
que pode mudar estado é o callback `onERC721Received`, que acontece depois da escrita.

## Modelo de atacante

| Atacante | Objetivo | Por que não consegue | Prova |
| --- | --- | --- | --- |
| Detentor do recebível | ceder a uma conta sem KYC (laranja) | `_update` exige `isVerified(to)` em mint e cessão | `test_RevertWhen_RecipientNotVerified` (3 rotas), `testFuzz_TransferRules`, `invariant_AssignmentRulesAlwaysHold` |
| Vendedor em disputa ou na véspera do prazo | ceder para fugir da disputa ou da carência | `_update` lê `isReceivableTransferLocked` do escrow do token | `test_RevertGiven_ReceivableLocked` (3 rotas) |
| Qualquer detentor durante um incidente | ceder com o sistema pausado | `_update` lê `FACTORY.paused()` antes da trava | `test_RevertGiven_SystemPaused` (3 rotas) |
| Smart account maliciosa no destino | reentrar pelo `onERC721Received` e furar uma regra | o estado já foi gravado; a nova cessão passa pelas mesmas regras | `test_Reentrancy_NestedTransferFollowsRules`, `test_Reentrancy_NestedTransferToVerifiedIsOrdinary` |
| Conta comum | emitir ou queimar recebível | `mint` e `burn` exigem escrow registrado | `test_RevertWhen_CallerNotRegisteredEscrow`, `testFuzz_RevertWhen_MintOrBurnByNonEscrow` |
| Outro escrow registrado | queimar o recebível de outra negociação | o `tokenId` vem do próprio `escrowId`, e o `burn` confere `escrowOf[tokenId] == msg.sender` | `test_RevertWhen_CallerNotTokenEscrow`, `test_RevertWhen_CloneEscrowWithSameIdBurnsOrMints` |
| Vendedor | reentrar na criação da negociação pelo mint | `mint` usa `_mint`, sem callback | supressão justificada na linha; `test_GivenReceivableNotMinted` |
| Escrow registrado | trocar o código do NFT | `upgradeToAndCall` fica no `ADMIN_ROLE` (Timelock) | `test_RevertWhen_UpgradeByEscrow` |
| Front-runner no deploy | inicializar antes da plataforma | proxy inicializado no constructor; implementação com `_disableInitializers` | `test_RevertWhen_InitializeOnImplementation`, `test_RevertWhen_InitializeTwice` |

**Teste de mutação** (cada regra removida isoladamente; código restaurado depois):

| Mutação | Testes que falharam |
| --- | --- |
| sem o KYC do destino | 3 testes de ramo, o fuzz de regras e `invariant_AssignmentRulesAlwaysHold` |
| sem a trava | `test_RevertGiven_ReceivableLocked`, o fuzz de regras e a invariante |
| sem a pausa | `test_RevertGiven_SystemPaused`, `test_Approve_AllowedWhilePausedAndLocked`, o fuzz de regras e a invariante |
| sem `escrowOf == msg.sender` no `burn` | `test_RevertWhen_CloneEscrowWithSameIdBurnsOrMints`. Este teste foi escrito durante a mutação: antes dela, só uma diferença de erro pegava a remoção, não o comportamento |

## Achados

| Id | Severidade | Achado | Destino |
| --- | --- | --- | --- |
| I-01 | Informativa | As regras confiam em três contratos (factory, registry e o escrow do token). Um upgrade defeituoso do escrow que faça `isReceivableTransferLocked` reverter bloqueia as cessões daquele grupo, mas não o `burn` | aceito: os três só mudam pelo Timelock; o `burn` não lê a trava |
| I-02 | Informativa | Uma conta que tinha KYC e foi revogada continua com o recebível e pode cedê-lo a uma conta com KYC; o pagamento a um detentor sem KYC fica retido (`PaymentHeld`, D44) | intencional (D26, D44); provado em `test_RevokedHolder_CanStillAssignToVerified` |
| I-03 | Informativa | Uma conta sem autorização recebe primeiro o erro de pausa, trava ou KYC, e só depois o `ERC721InsufficientApproval` | ordem do LLD; nenhuma informação sensível vaza |
| I-04 | Informativa | `safeTransferFrom` para um contrato sem `onERC721Received` reverte com `ERC721InvalidReceiver`; `transferFrom` funciona | comportamento padrão do ERC-721; as smart accounts da M5 implementam o receptor |
| I-05 | Informativa | `tokenURI` devolve vazio (sem `_baseURI`) | a API expõe os dados da negociação; não há metadados on-chain por desenho (D43) |
| I-06 | Informativa | Nome e símbolo ("Smart Escrow Receivable", "SERCV") são proposta da implementação (OPEN-33) | confirmar com o produto antes do homolog; mudar depois exige upgrade com `reinitializer` |

Nenhum achado alto, médio ou baixo.

## Divergências do LLD

- **Construtor e inicialização:** o catálogo dizia `initialize(accessManager, factory, identityRegistry)`. Valeu o
  deploy (n4, n5) e a PROP-22: imutáveis no constructor e `initialize(accessManager)`. Catálogo corrigido.
- **`burn` confere o registro na factory antes do `escrowId()`**, para uma conta sem código receber `NotEscrow`.
  Diagrama atualizado (nós I10, C09, R08).
- **`burn` apaga `escrowOf`** (o catálogo de storage já previa a escrita pelo `burn`): `escrowOf` de um token queimado
  é zero, como diz a interface.
- **`testFuzz_ReceivableLockWindow`** depende do cálculo da janela no Escrow e fica com a #8; aqui a trava vem do mock.

## Gates (sandbox)

| Gate | Resultado |
| --- | --- |
| `forge fmt --check`, `forge lint --deny warnings` | PASS (uma supressão justificada: `unsafe-oz-erc721-mint`) |
| `FOUNDRY_PROFILE=ci forge test` | 140 testes passando (34 do ReceivableNFT, incluindo 3 invariantes) |
| `forge coverage` (`src/ReceivableNFT.sol`) | 100% de linhas, statements, branches e funções |
| `slither --fail-low` | PASS; só os informativos `assembly` e de nomenclatura |
| Validação dos diagramas de `docs/` | ver o job `documentacao` do CI |
