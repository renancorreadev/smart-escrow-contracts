# Revisão de segurança do diff: Escrow, inicialização e fluxos de valor (issue #8)

| Item | Valor |
| --- | --- |
| Repositório e branch | `smart-escrow-contracts`, `feat/escrow-value-flows` (a partir de `164d35f`) |
| Issue | #8, `[ADR-0009] - Escrow: inicialização e fluxos de valor` (marco M3 Núcleo) |
| Método | `differential-review`: triagem por risco, leitura de todo o diff e das integrações com a factory, o BRL, o NFT e o registro reais, modelo de atacante por função, provas em teste, teste de mutação manual |
| Revisor | Claude, numa etapa separada da implementação; aprovação no PR |
| Confiança | alta para os fluxos de valor; disputa, reversão e reembolso são revisados na #9 |

## Triagem

| Arquivo | Risco | Motivo |
| --- | --- | --- |
| `src/Escrow.sol` | **crítico** | custódia: emite e queima o BRL, recebe e entrega o ativo, decide quem o banco paga |
| `src/interfaces/IEscrow.sol` | baixo | erros `EnforcedPause` e `InvalidAccount` |
| `test/**`, `docs/lld/**` | baixo | testes, mocks maliciosos, árvores BTT e LLD |

## Superfície externa conferida

Mudam estado nesta entrega: `initialize` (só a factory), `fundPayment` (`BRL_MINTER`), `depositDelivery` (vendedor),
`attest` (`ATTESTOR`), `settle` (partes, detentor ou `SETTLER`) e `releaseHeldPayment` (qualquer). As chamadas
externas são:
- **contratos próprios** (factory, `AccessManager`, BRL, NFT, registry), atualizados só pelo Timelock;
- **token de entrega**, não confiável, chamado sempre **depois** de o estado estar gravado, sob `nonReentrant`.

## Modelo de atacante

| Atacante | Objetivo | Por que não consegue | Prova |
| --- | --- | --- | --- |
| Chave `BRL_MINTER` roubada | emitir BRL em dobro | `AlreadyFulfilled`; uma emissão por negociação, no valor exato | `test_RevertGiven_PaymentAlreadyFunded`, `invariant_BrlBalanceMatchesState` (mutação provou) |
| Upgrade defeituoso do BRL | registrar pagamento com menos BRL | checagem do saldo recebido (D100) | `test_RevertWhen_MintedAmountMismatch` |
| Signer com atraso de papel | agir direto na negociação | `RoleHasExecutionDelay` (D62) | um teste por papel (`BRL_MINTER`, `ATTESTOR`, `SETTLER`) |
| escrow-api comprometida | atestar com valor menor para fugir da alçada | `AmountMismatch` (D50) | `testFuzz_RevertWhen_DeclaredAmountDiffers` |
| Terceiro | depositar no lugar do vendedor, ou atestar entrega on-chain | `Unauthorized`, `WrongCounterpartKind` | `test_RevertWhen_CallerNotSeller`, `test_RevertGiven_DeliveryOnChain` |
| Token da allowlist com taxa ou rebase | depositar menos do que o combinado | checagem do saldo recebido (D47) | `testFuzz_RevertWhen_FeeOnTransferToken` |
| ERC-721 mentiroso | marcar entrega sem transferir | `ownerOf` depois do `transferFrom` (D98) | `test_RevertGiven_Erc721ThatDoesNotMoveTheToken` |
| Token de entrega malicioso | reentrar no depósito ou na liquidação | estado final gravado antes e `nonReentrant` | `test_Reentrancy_TokenReentersOnDeposit`, `test_Reentrancy_TokenReentersOnSettle` |
| Qualquer conta | liquidar negociação alheia | só partes, detentor ou `SETTLER` | `test_RevertWhen_CallerIsNotAPartyTheHolderOrASettler` |
| Comprador ou vendedor | liquidar antes de um MED chegar | carência on-chain, sem desconto de pausa (D133, PROP-32) | `test_RevertGiven_SettlementHoldRunning`, `test_Settle_HoldNotExtendedByPause`, `invariant_NoSettlementDuringHold` |
| Detentor sem KYC (laranja) | receber o pagamento | `PaymentHeld`; libera só com KYC do detentor atual (D44) | `test_GivenHolderLacksKyc`, `test_RevertGiven_HolderStillLacksKyc` |
| Vendedor | ceder o recebível na véspera ou durante a carência | `isReceivableTransferLocked` lido pelo NFT real | `testFuzz_ReceivableLockWindow` |
| Qualquer conta | inicializar um proxy do beacon fora da factory | `NotFactory`; implementação com `_disableInitializers` | `test_RevertWhen_CallerNotFactory`, `test_RevertWhen_CalledOnTheImplementation` |

**Teste de mutação** (cada regra removida isoladamente; código restaurado depois):

| Mutação | Testes que falharam |
| --- | --- |
| sem a checagem da carência no `settle` | `test_RevertGiven_SettlementHoldRunning`, `invariant_NoSettlementDuringHold` |
| `Settled` queimando só a taxa | `test_GivenHolderHasKyc`, `testFuzz_Settle_FeeConservation`, `invariant_BrlBalanceMatchesState` |
| `fundPayment` sem `AlreadyFulfilled` | `test_RevertGiven_PaymentAlreadyFunded`, `invariant_BrlBalanceMatchesState` |
| `settle` ignorando o KYC do detentor | cinco testes de `settle` e `releaseHeldPayment` |

## Achados

| Id | Severidade | Achado | Destino |
| --- | --- | --- | --- |
| L-01 | Baixa | Se o token de entrega bloquear o comprador (lista de bloqueio, pausa do emissor), a entrega ao comprador reverte e o `settle` não completa: a negociação fica em `Ready`. Não há perda, mas o BRL fica parado | **encaminhado à #9:** a saída é `openDispute` (permitida em `Ready`) e `resolveDispute(Refund)`, que precisa devolver a entrega por retirada (`withdrawReturnedDelivery`, pull) e não por envio. A #9 deve ter um teste para esse caso. A allowlist (T26) é a primeira barreira |
| I-01 | Informativa | Até a #9, o contrato não herda `IEscrow` (faltam as funções de disputa); eventos e erros saem pela interface qualificada, com os mesmos seletores e tópicos | provado pelos `expectEmit` e `expectRevert` com `IEscrow.X` |
| I-02 | Informativa | `initialize` confere que o `tokenId` devolvido pelo NFT é o `escrowId` (`assert`) | defesa contra divergência entre os dois contratos; só um upgrade errado dispararia |
| I-03 | Informativa | No `settle`, as queimas (contratos próprios) vêm antes da entrega ao comprador (token não confiável, sempre por último) | ordem escolhida para que a única chamada não confiável seja a final |
| I-04 | Informativa | Supressões com justificativa: `block-timestamp` (prazos e carência em dias), `divide-before-multiply` (arredondamento ao centavo, D90), `reentrancy-events` e Slither `reentrancy-balance` (leitura do saldo antes e depois do mint é a própria checagem D100, sob `nonReentrant`) | aceitas |
| I-05 | Informativa | A cobertura de branches é 97,6%; o ramo não coberto (`Disputed` em `isReceivableTransferLocked`) e o cálculo de `arbitrationEndsAt` com disputa são da #9 | coberto na #9 |

Nenhum achado alto ou médio.

## Divergências do LLD

- **Constructor com seis endereços imutáveis** (`FACTORY`, `ACCESS_MANAGER`, `BRL_TOKEN`, `RECEIVABLE_NFT`,
  `IDENTITY_REGISTRY`, `TIMELOCK`), como manda o deploy n10. A issue dizia só `constructor(factory)`.
- **Struct de storage completa desde já**, com os campos de disputa, para o layout do beacon não mudar na #9.
- **Views novas:** `heldNetAmount()` e os getters dos imutáveis.
- **Erros novos na `IEscrow`:** `EnforcedPause` (mesmo seletor do OpenZeppelin) e `InvalidAccount`.

## Gates (sandbox)

| Gate | Resultado |
| --- | --- |
| `forge fmt --check`, `forge lint --deny warnings` | PASS |
| `FOUNDRY_PROFILE=ci forge test` | 280 testes passando (65 do `Escrow`, incluindo 5 invariantes com cerca de 16 mil chamadas) |
| `forge coverage` (`src/Escrow.sol`) | linhas 98,9%, statements 96,8%, branches 97,6%, funções 100% |
| `slither --fail-low` (código de saída lido sem pipe) | exit 0; só os informativos `assembly` e de nomenclatura |
| Diagramas de `docs/` | 29 PASS |
