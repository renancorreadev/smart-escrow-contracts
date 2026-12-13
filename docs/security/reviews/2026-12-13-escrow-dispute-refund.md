# Revisão de segurança do diff: Escrow, disputa, reversão e reembolso (issue #9)

| Item | Valor |
| --- | --- |
| Repositório e branch | `smart-escrow-contracts`, `feat/escrow-dispute-refund` (a partir de `ef99971`) |
| Issue | #9, `[ADR-0008] - Escrow: disputa, reversão e reembolso` (marco M3 Núcleo) |
| Método | `differential-review`: leitura de todo o diff, inclusive a refatoração do `settle` em `_settle`; modelo de atacante por função; provas em teste; teste de mutação manual |
| Revisor | Claude, numa etapa separada da implementação; aprovação no PR |
| Confiança | alta; as invariantes do núcleo com todos os caminhos misturados ficam com a #10, e a auditoria independente, com a #11 |

## Triagem

| Arquivo | Risco | Motivo |
| --- | --- | --- |
| `src/Escrow.sol` | **crítico** | caminhos de saída do dinheiro: reembolso, reversão por MED, decisão do árbitro e devolução da entrega |
| `test/**`, `docs/lld/**` | baixo | testes, token com lista de bloqueio, árvores BTT e LLD |

## O que mudou no contrato

- Funções novas: `openDispute`, `resolveDispute`, `reassignArbiter`, `reversePayment`, `refund` e
  `withdrawReturnedDelivery`.
- O contrato passa a herdar `IEscrow`; o compilador confere que toda a interface está implementada.
- `settle` e `resolveDispute(DeliveryFulfilled)` usam o mesmo `_settle`. `refund`, `resolveDispute(Refund)` e
  `reversePayment` usam o mesmo `_refund`.
- A checagem da carência virou `_requireHoldOver`, aplicada também na decisão pela entrega (PROP-31).
- `_refund` só chama contratos próprios (BRL e NFT). A entrega on-chain fica marcada para o vendedor retirar
  (D99): nenhum token de terceiros é tocado num reembolso.

## Modelo de atacante

| Atacante | Objetivo | Por que não consegue | Prova |
| --- | --- | --- | --- |
| Parte em atraso | abrir disputa depois do prazo para fugir do reembolso | `DeadlinePassed` em `Active` (D92) | `test_RevertGiven_StateActiveAtOrAfterDeadline` (mutação provou) |
| Comprador do recebível | disputar uma negociação que não negociou | só comprador e vendedor (D100) | `test_RevertWhen_CallerNotAParty` |
| Vendedor | ceder o recebível durante a disputa | `isReceivableTransferLocked` em `Disputed` | `test_WhenReasonNotEmpty` |
| Árbitro com chave roubada | decidir depois de revogado | `ArbiterRevoked` (D67) | `test_RevertWhen_ArbiterLostTheRole` (mutação provou) |
| Outro árbitro | decidir disputa alheia | `NotArbiter` | `test_RevertWhen_CallerNotTheArbiter` |
| Parte | usar a disputa para liquidar antes da carência | `SettlementHoldActive` também no `resolveDispute` (PROP-31) | `test_RevertGiven_SettlementHoldRunning` |
| Árbitro | decidir pela entrega sem dinheiro ou sem o ativo | `PaymentNotFunded`, `DeliveryNotDeposited` | `test_RevertGiven_PaymentNotFunded`, `test_RevertGiven_OnChainDeliveryNotDeposited` |
| Pausa prolongada | consumir o prazo de arbitragem | o prazo desconta o tempo pausado (D94) | `test_GivenAPauseDuringTheArbitration` (mutação provou) |
| Safe ou conta comum | trocar o árbitro sem o Timelock | `Unauthorized` | `test_RevertWhen_CallerNotTimelock` |
| Governança | nomear uma parte, o próprio árbitro ou alguém sem papel | `InvalidArbiter` (D95, D106) | `test_RevertWhen_ReplacementInvalid` |
| Chave `PAYMENT_REVERSER` roubada | reverter negociação liquidada | `InvalidState` em `Settled` e `PaymentHeld` (I-C18) | `test_RevertGiven_StateSettledOrPaymentHeld` |
| Qualquer um, durante incidente | reverter com o sistema pausado | `EnforcedPause` (PROP-34) | `reversePayment.t.sol:test_RevertGiven_SystemPaused` |
| Sistema pausado ou plataforma fora | prender o dinheiro do comprador | `refund` e `withdrawReturnedDelivery` não leem a pausa (D55, D99) | `refund.t.sol:test_GivenSystemPaused`, `test_GivenErc20Delivery` |
| Token que bloqueia o vendedor | travar o reembolso do comprador | `_refund` não toca o token; a retirada fica pendente | `test_GivenDeliveryTokenBlocksTheSeller`, `test_GivenTokenRejectsTheTransfer` |
| Vendedor bloqueado | retirar para outro endereço e furar o congelamento | sem parâmetro de destino (D105) | `test_GivenTokenRejectsTheTransfer` |

**Teste de mutação** (cada regra removida isoladamente; código restaurado depois):

| Mutação | Resultado |
| --- | --- |
| `resolveDispute` sem `ArbiterRevoked` | `test_RevertWhen_ArbiterLostTheRole` falhou |
| `arbitrationEndsAt` sem o desconto da pausa | `test_GivenAPauseDuringTheArbitration` falhou |
| `reversePayment` aceitando `Settled` e `PaymentHeld` | `test_RevertGiven_StateSettledOrPaymentHeld` falhou. O saldo de BRL seria uma segunda barreira só parcial: com taxa zero, um `PaymentHeld` guarda o valor inteiro, e a reversão passaria. Só a checagem de estado fecha esse caso |
| `openDispute` em `Active` depois do prazo | `test_RevertGiven_StateActiveAtOrAfterDeadline` falhou |

## Achados

| Id | Severidade | Achado | Destino |
| --- | --- | --- | --- |
| L-01 da #8 | Baixa | Token de entrega que bloqueia o comprador deixa a negociação presa em `Ready` | **resolvido:** a saída é disputa com `Refund`, que não toca o token; o vendedor retira depois. Provado em `test_GivenDeliveryTokenBlocksTheBuyer` |
| I-01 | Informativa | Uma parte pode abrir disputa em `Ready` só para atrasar a liquidação (até 24 dias mais pausas) | aceito no LLD: o mérito é do árbitro, e a reversão continua possível |
| I-02 | Informativa | Num `PaymentHeld`, não há reembolso nem reversão: o pagamento espera o KYC do detentor sem prazo | questão de negócio já aberta (P14, compliance) |
| I-03 | Informativa | `openDispute` não tem `nonReentrant`: só faz chamadas `view` a contratos próprios (factory) | conforme o LLD |
| I-04 | Informativa | Slither `uninitialized-local` no `refund` (variável `reason` atribuída em todos os ramos) | corrigido: valor inicial explícito |

Nenhum achado alto ou médio pendente.

## Divergências do LLD

- `reassignArbiter` também recusa o próprio árbitro atual e quem tem `ARBITER` com atraso (D106 já previa "diferente
  do atual"; o atraso segue a D62).
- `refund` em `Disputed` usa o mesmo `arbitrationEndsAt` do `resolveDispute`: o fim é exclusivo para o árbitro
  (`now < endsAt`) e inclusivo para o reembolso (`now >= endsAt`), sem janela sobreposta.

## Gates (sandbox)

| Gate | Resultado |
| --- | --- |
| `forge fmt --check`, `forge lint --deny warnings` | PASS |
| `FOUNDRY_PROFILE=ci forge test` | 327 testes passando (47 das funções novas) |
| `forge coverage` (`src/Escrow.sol`) | 100% de linhas, statements, branches e funções |
| `slither --fail-low` (código de saída lido sem pipe) | exit 0 |
| Diagramas de `docs/` | 29 PASS |
