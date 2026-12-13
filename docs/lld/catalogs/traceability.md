# Matriz de rastreabilidade

> Status: **PROPOSED**. Requisito → nó do fluxo → evento ou erro → teste previsto → invariante ou ameaça. Os nomes
> de teste seguem a convenção `test_<Comportamento>` e `test_RevertWhen_<Condição>`; invariantes com handler usam
> `invariant_<Propriedade>`. Nada aqui foi implementado: os testes são o contrato da próxima etapa.

## Criação e inicialização

**`createEscrow` implementado (issue #7).** Os nomes previstos abaixo foram consolidados em um teste por ramo da árvore
`test/integration/concrete/escrow-factory/create-escrow/createEscrow.tree`; cada teste cobre todas as variantes do
erro daquele nó:

| Previsto | Implementado |
| --- | --- |
| `test_RevertWhen_FrontRunnerUsesVoucher` | `test_RevertWhen_CallerNotBuyer` |
| `test_RevertWhen_VoucherExpired` | `test_RevertWhen_VoucherExpired` (no próprio `voucherDeadline`) |
| `test_RevertWhen_VoucherReused`, `test_RevertWhen_VoucherRevoked` | `test_RevertGiven_VoucherUsed`, `test_RevertGiven_VoucherRevoked`, `invariant_ForbiddenCreationsNeverSucceed` |
| `test_RevertWhen_ArbiterIsParty`, `test_RevertWhen_BuyerIsSeller` | `test_RevertWhen_PartiesInvalid` (cinco variantes) |
| `testFuzz_RevertWhen_AmountNotCentMultiple` | `testFuzz_CreateEscrow_PaymentAmountRule`, `test_RevertWhen_PaymentAmountInvalid`, `test_RevertWhen_OffChainDeliveryAmountInvalid`, `test_CreateEscrow_PaymentOfOneCent` |
| `test_RevertWhen_DeadlineBeforeVoucherDeadline` | `test_RevertWhen_DeadlineNotAfterVoucherDeadline` |
| `test_RevertWhen_DeliveryAssetNotAllowed` | `test_RevertWhen_OnChainDeliveryAssetNotAllowed`, `test_RevertWhen_OffChainDeliveryHasAnAsset`, `test_RevertWhen_OnChainErc20DeliveryAmountZero` |
| `test_RevertWhen_VoucherReplayedOnOtherChain`, `test_RevertWhen_ApproverRevoked` | `test_RevertWhen_VoucherReplayedOnOtherChain`, `test_RevertWhen_VoucherReplayedOnOtherFactory`, `test_RevertWhen_ApproverSignatureInvalid` (sem papel, com atraso, malformada, campo alterado), `test_RevertWhen_ApproverSignatureHighS` |
| `test_RevertWhen_SellerDidNotAccept` | `test_RevertWhen_SellerSignatureInvalid`, `test_WhenSellerIsASmartAccount`, `test_Reentrancy_SellerAccountCannotReenter` |
| `test_RevertWhen_ArbiterWithoutRole` | `test_RevertWhen_ArbiterNotAuthorized` (sem papel e com atraso) |
| `test_RevertWhen_PartyWithoutKyc` | `test_RevertWhen_APartyNotVerified` (comprador e vendedor isolados) |
| `testFuzz_CreateEscrow_AddressMatchesPrediction(PerGroup)` | `testFuzz_CreateEscrow_AddressMatchesPredictionPerGroup`, `invariant_DealsStayRegisteredInTheirGroup` |
| `test_CreateEscrow_MintsReceivableToSeller` | `test_WhenDeliveryOffChain` (com o mock do Escrow, que faz o mint) |
| `test_RevertWhen_VoucherForInactiveGroup` | `test_RevertWhen_GroupNotActive` |
| `test_SettlementHoldChange_DoesNotAffectOpenEscrow` | `test_WhenHoldWithinBounds_OpenEscrowsKeepTheirHold` |

As linhas do `Escrow.initialize` (ADR 0002, D92) ficam com a #8.

| Requisito | Função | Caminho (nó) | Resultado esperado | Teste previsto | Invariante / ameaça |
| --- | --- | --- | --- | --- | --- |
| D46 | `createEscrow` | C01 = Não | `NotBuyer` | `test_RevertWhen_FrontRunnerUsesVoucher` | T24 |
| D24, D61 | `createEscrow` | C02 = Não | `VoucherExpired` | `test_RevertWhen_VoucherExpired` (exatamente no `voucherDeadline`) | T23 |
| D24, D66 | `createEscrow` | C03 = Used / Revoked | `VoucherAlreadyUsed` / `VoucherIsRevoked` | `test_RevertWhen_VoucherReused`, `test_RevertWhen_VoucherRevoked` | I-C9, T23 |
| D95 | `createEscrow` | C04 = Não | `InvalidParties` | `test_RevertWhen_ArbiterIsParty`, `test_RevertWhen_BuyerIsSeller` | — |
| D90 | `createEscrow` | C05, C10 = Não | `InvalidAmount` | `testFuzz_RevertWhen_AmountNotCentMultiple` | — |
| D95 | `createEscrow` | C06 = Não | `InvalidDeadline` | `test_RevertWhen_DeadlineBeforeVoucherDeadline` | — |
| D47, D63 | `createEscrow` | C08 = Não | `DeliveryAssetNotAllowed` | `test_RevertWhen_DeliveryAssetNotAllowed` | T26 |
| D24, D62 | `createEscrow` | C11 = Não | `InvalidApproverSignature` | `test_RevertWhen_VoucherReplayedOnOtherChain`, `test_RevertWhen_ApproverRevoked` | T23 |
| D74, D90 | `createEscrow` | C12 = Não | `InvalidSellerSignature` | `test_RevertWhen_SellerDidNotAccept` | — |
| D56 | `createEscrow` | C13 = Não | `ArbiterNotAuthorized` | `test_RevertWhen_ArbiterWithoutRole` | — |
| D72 | `createEscrow` | C14 = Não | `PartyNotVerified` | `test_RevertWhen_PartyWithoutKyc` | — |
| D25 | `createEscrow` | I05, C15 | endereço = `predictEscrowAddress` | `testFuzz_CreateEscrow_AddressMatchesPrediction` | I-C9 |
| D95 | `createEscrow` | E02 antes de I06 | mint do NFT aceito | `test_CreateEscrow_MintsReceivableToSeller` | I-C7 |
| ADR 0002 | `initialize` | C00 | `InvalidInitialization` | `test_RevertWhen_InitializeOnImplementation`, `test_RevertWhen_InitializeTwice` | T25 |
| D92 | `initialize` | C01 = Não | `NotFactory` | `test_RevertWhen_InitializeNotFromFactory` | T25 |
| D122, PROP-33 | `createEscrow` | C16 = Não | `GroupNotActive` | `test_RevertWhen_VoucherForInactiveGroup` | T52 |
| D122 | `createEscrow` | I05, C15 | endereço = `predictEscrowAddress(escrowId, groupId)` | `testFuzz_CreateEscrow_AddressMatchesPredictionPerGroup` | I-C9, I-C19 |
| D133 | `createEscrow` | S05 | carência fotografada | `test_SettlementHoldChange_DoesNotAffectOpenEscrow` | — |

## Fluxos de valor

| Requisito | Função | Caminho (nó) | Resultado esperado | Teste previsto | Invariante / ameaça |
| --- | --- | --- | --- | --- | --- |
| D78 | `fundPayment` | C05 = Não | `AlreadyFulfilled` | `test_RevertWhen_FundPaymentTwice` | I-C15, T39 |
| D62 | `fundPayment` | C02 = Não | `RoleHasExecutionDelay` | `test_RevertWhen_MinterRoleHasDelay` | — |
| D72 | `fundPayment`, `depositDelivery`, `attest` | C04 / C03 = Não | `DeadlinePassed` | `test_RevertWhen_ActionAtDeadline` (exatamente no `deadline`) | T28 |
| D100 | `fundPayment` | C07 = Não | `BalanceMismatch` | `test_RevertWhen_MintedAmountMismatch` (BRL de teste com defeito) | I-C15 |
| D47 | `depositDelivery` | C07 = Não | `BalanceMismatch` | `testFuzz_RevertWhen_FeeOnTransferToken` | T26, I-C1 |
| D92, D98 | `depositDelivery` | C08 = Não | `DeliveryNotReceived` | `test_RevertWhen_Erc721NotReceived` | — |
| D50 | `attest` | C08 = Não | `AmountMismatch` | `testFuzz_RevertWhen_DeclaredAmountDiffers` | T13, I-C11 |
| I-C10 | `attest`, `depositDelivery` | C05 / C04 = Não | `WrongCounterpartKind` | `test_RevertWhen_AttestOnChainDelivery` | I-C10 |
| D53 | `settle` | C02, C03 = Não | `Unauthorized` | `test_RevertWhen_SettleByStranger`; `test_Settle_ByEachAllowedCaller` | T14 |
| D51 | `settle` | C01 = Não | `InvalidState` | `test_RevertWhen_SettleNotReady` | I-C6 |
| D64, D69, D90 | `settle` | S02, S03 | `net + fee == amount`; `fee` múltiplo de `CENT` | `testFuzz_Settle_FeeConservation` | I-C2, I-C3 |
| D44, D98 | `settle` | C04 = Não | `PaymentHeld`; entrega vai ao comprador | `test_Settle_HoldsPaymentWhenHolderLacksKyc` | T29 |
| D77 | `settle` | I06 | saldo de BRL = 0 em `Settled` | `invariant_BrlBurnedOnOutcome` | I-C16 |
| D133 | `settle` | C07 = Não | `SettlementHoldActive` | `test_RevertWhen_SettleDuringHold`; `test_Settle_AtHoldEnd`; `test_Settle_HoldNotExtendedByPause` | I-C17, T50 |
| D73 | `releaseHeldPayment` | qualquer chamador | `Settled`; `HeldPaymentReleased` | `test_ReleaseHeldPayment_ByAnyone` | I-O14 |
| D44 | `releaseHeldPayment` | C02 = Não | `HolderNotVerified` | `test_RevertWhen_ReleaseWithoutKyc` | — |

**Fluxos de valor implementados (issue #8).** Testes em `test/integration/concrete/escrow/` (um por folha das árvores),
`test/unit/escrow/Escrow.t.sol` e `test/invariant/escrow/EscrowValueFlows.invariant.t.sol`:

| Previsto | Implementado |
| --- | --- |
| `test_RevertWhen_FundPaymentTwice` | `fundPayment.t.sol:test_RevertGiven_PaymentAlreadyFunded` |
| `test_RevertWhen_MinterRoleHasDelay` | `test_RevertWhen_BrlMinterHasAnExecutionDelay` (e o mesmo para `ATTESTOR` e `SETTLER`) |
| `test_RevertWhen_ActionAtDeadline` | `test_RevertWhen_AtOrAfterDeadline` em `fundPayment`, `attest` e `depositDelivery` |
| `test_RevertWhen_MintedAmountMismatch` | `test_RevertWhen_MintedAmountMismatch` (BRL defeituoso num grupo próprio) |
| `testFuzz_RevertWhen_FeeOnTransferToken` | `testFuzz_RevertWhen_FeeOnTransferToken`, `test_RevertGiven_Erc20ThatTakesAFeeOnTransfer` |
| `test_RevertWhen_Erc721NotReceived` | `test_RevertGiven_Erc721ThatDoesNotMoveTheToken` |
| `testFuzz_RevertWhen_DeclaredAmountDiffers` | `testFuzz_RevertWhen_DeclaredAmountDiffers`, `test_RevertWhen_DeclaredAmountDiffers` |
| `test_RevertWhen_AttestOnChainDelivery` | `attest.t.sol:test_RevertGiven_DeliveryOnChain`, `depositDelivery.t.sol:test_RevertGiven_DeliveryOffChain` |
| `test_RevertWhen_SettleByStranger`; `test_Settle_ByEachAllowedCaller` | `test_RevertWhen_CallerIsNotAPartyTheHolderOrASettler`; `test_GivenHolderHasKyc_EachAllowedCaller` |
| `test_RevertWhen_SettleNotReady` | `settle.t.sol:test_RevertGiven_StateNotReady` |
| `testFuzz_Settle_FeeConservation` | `testFuzz_Settle_FeeConservation`, `test_Settle_ZeroFee` |
| `test_Settle_HoldsPaymentWhenHolderLacksKyc` | `settle.t.sol:test_GivenHolderLacksKyc`, `test_GivenErc721Delivery` (entrega ao comprador em `PaymentHeld`) |
| `invariant_BrlBurnedOnOutcome` | `invariant_BrlBalanceMatchesState`, `invariant_SupplyEqualsDealBalances` |
| `test_RevertWhen_SettleDuringHold`; `test_Settle_AtHoldEnd`; `test_Settle_HoldNotExtendedByPause` | `test_RevertGiven_SettlementHoldRunning`; `test_GivenHolderHasKyc` (exatamente em `releaseAt`); `test_Settle_HoldNotExtendedByPause`; `invariant_NoSettlementDuringHold` |
| `test_ReleaseHeldPayment_ByAnyone` | `releaseHeldPayment.t.sol:test_GivenHolderRegainedKyc` |
| `test_RevertWhen_ReleaseWithoutKyc` | `test_RevertGiven_HolderStillLacksKyc` |
| (novos) | `invariant_DeliveryCustody` (I-C1), `invariant_StatesNeverGoBack` (I-C4, I-C5), `testFuzz_ReceivableLockWindow` (herdado da #6), reentrância por token na entrada e na saída |

## Disputa e reembolso

| Requisito | Função | Caminho (nó) | Resultado esperado | Teste previsto | Invariante / ameaça |
| --- | --- | --- | --- | --- | --- |
| D92 | `openDispute` | C03 = Não | `DeadlinePassed` | `test_RevertWhen_DisputeAfterDeadlineInActive` | T28 |
| D100 | `openDispute` | C01 = Não | `Unauthorized` | `test_RevertWhen_DisputeByHolder` | — |
| D60 | `openDispute` → NFT | trava | `ReceivableLocked` na cessão | `test_Receivable_LockedDuringDispute` | I-C7 |
| D67 | `resolveDispute` | C03 = Não | `ArbiterRevoked` | `test_RevertWhen_RevokedArbiterResolves` | — |
| D54, D94 | `resolveDispute` | C04 = Não | `ArbitrationPeriodOver` | `test_RevertWhen_ResolveAfterArbitrationPeriod`; `test_ArbitrationDeadline_ExtendedByPause` | — |
| D92 | `resolveDispute` | C06 = Não | `PaymentNotFunded` | `test_RevertWhen_DeliveryDecisionWithoutPayment` | — |
| D100 | `resolveDispute` | C08 = Não | `DeliveryNotDeposited` | `test_RevertWhen_DeliveryDecisionWithoutOnChainAsset` | — |
| PROP-31 | `resolveDispute` | C09 = Não | `SettlementHoldActive` | `test_RevertWhen_DeliveryDecisionDuringHold` | I-C17, T50 |
| D135 | `reversePayment` | C03 = Não | `InvalidState` | `test_RevertWhen_ReversePaymentSettled`, `test_RevertWhen_ReversePaymentHeld` | I-C18, T53 |
| D135 | `reversePayment` | C04 = Não | `PaymentNotFunded` | `test_RevertWhen_ReversePaymentNotFunded` | — |
| D135 | `reversePayment` | C01, C02 = Não | `Unauthorized`, `RoleHasExecutionDelay` | `test_RevertWhen_ReversePaymentByStranger`, `test_RevertWhen_ReversePaymentWithDelayedRole` | T53 |
| PROP-34 | `reversePayment` | C00 = Não | `EnforcedPause` | `test_RevertWhen_ReversePaymentPaused` | T53 |
| D135 | `reversePayment` | sucesso em `Active`, `Ready`, `Disputed` | `PaymentReversed`; `Refunded(PaymentReversed)`; BRL zero | `test_ReversePayment_FromEachOpenState` | I-C16, T50 |
| PROP-38 | `ReceivableNFT` | carência em curso | `ReceivableLocked` | `test_Receivable_LockedDuringHold` | T50 |
| D71 | `reassignArbiter` | E01 | prazo não reinicia | `test_ReassignArbiter_DoesNotResetDeadline` | — |
| D51 | `refund` | C02 = Não | `DeadlineNotReached` | `test_RevertWhen_RefundBeforeDeadline` (1 s antes) | T28 |
| D51 | `refund` | estado `Ready` | `InvalidState` | `test_RevertWhen_RefundInReady` | I-C6 |
| D55 | `refund` | sem pausa | reembolso com o sistema pausado | `test_Refund_WorksWhilePaused` | I-C13 |
| D99 | `refund` | E02 | devolução pendente; reembolso não depende do token | `test_Refund_SucceedsWhenDeliveryTokenBlocksSeller` | — |
| D100 | `refund` | V01 | `paidAmount = 0` sem BRL | `test_Refund_ReportsZeroWhenNeverFunded` | I-O14 |
| D99 | `withdrawReturnedDelivery` | falha do token | devolução continua pendente | `test_Withdraw_StaysPendingWhenTokenReverts` | — |

**Disputa e reembolso implementados (issue #9).** Testes em `test/integration/concrete/escrow/{open-dispute,
resolve-dispute,reassign-arbiter,reverse-payment,refund,withdraw-returned-delivery}/`, um por folha:

| Previsto | Implementado |
| --- | --- |
| `test_RevertWhen_DisputeAfterDeadlineInActive` | `openDispute.t.sol:test_RevertGiven_StateActiveAtOrAfterDeadline` |
| `test_RevertWhen_DisputeByHolder` | `openDispute.t.sol:test_RevertWhen_CallerNotAParty` |
| `test_Receivable_LockedDuringDispute` | `openDispute.t.sol:test_WhenReasonNotEmpty` (cessão revertendo com `ReceivableLocked` no NFT real) |
| `test_RevertWhen_RevokedArbiterResolves` | `resolveDispute.t.sol:test_RevertWhen_ArbiterLostTheRole` |
| `test_RevertWhen_ResolveAfterArbitrationPeriod`; `test_ArbitrationDeadline_ExtendedByPause` | `resolveDispute.t.sol:test_RevertWhen_ArbitrationPeriodOver`; `refund.t.sol:test_GivenAPauseDuringTheArbitration` |
| `test_RevertWhen_DeliveryDecisionWithoutPayment` | `resolveDispute.t.sol:test_RevertGiven_PaymentNotFunded` |
| `test_RevertWhen_DeliveryDecisionWithoutOnChainAsset` | `resolveDispute.t.sol:test_RevertGiven_OnChainDeliveryNotDeposited` |
| `test_RevertWhen_DeliveryDecisionDuringHold` | `resolveDispute.t.sol:test_RevertGiven_SettlementHoldRunning` |
| `test_RevertWhen_ReversePaymentSettled`, `…Held` | `reversePayment.t.sol:test_RevertGiven_StateSettledOrPaymentHeld` |
| `test_RevertWhen_ReversePaymentNotFunded` | `test_RevertGiven_PaymentNotFunded` |
| `test_RevertWhen_ReversePaymentByStranger`, `…WithDelayedRole` | `test_RevertWhen_CallerLacksPaymentReverserRole`, `test_RevertWhen_PaymentReverserHasAnExecutionDelay` |
| `test_RevertWhen_ReversePaymentPaused` | `reversePayment.t.sol:test_RevertGiven_SystemPaused` |
| `test_ReversePayment_FromEachOpenState` | `test_WhenCommitmentNotEmpty_FromEachOpenState` (Active, Ready, Disputed e Ready depois da carência) |
| `test_Receivable_LockedDuringHold` | `Escrow.t.sol:testFuzz_ReceivableLockWindow` (#8) |
| `test_ReassignArbiter_DoesNotResetDeadline` | `reassignArbiter.t.sol:test_WhenReplacementValid` |
| `test_RevertWhen_RefundBeforeDeadline` | `refund.t.sol:test_RevertWhen_BeforeDeadline` |
| `test_RevertWhen_RefundInReady` | `refund.t.sol:test_RevertGiven_StateNeitherActiveNorDisputed` |
| `test_Refund_WorksWhilePaused` | `refund.t.sol:test_GivenSystemPaused` |
| `test_Refund_SucceedsWhenDeliveryTokenBlocksSeller` | `refund.t.sol:test_GivenDeliveryTokenBlocksTheSeller` |
| `test_Refund_ReportsZeroWhenNeverFunded` | `refund.t.sol:test_GivenPaymentNeverFunded` |
| `test_Withdraw_StaysPendingWhenTokenReverts` | `withdrawReturnedDelivery.t.sol:test_GivenTokenRejectsTheTransfer` (também cobre o vendedor bloqueado e a nova tentativa) |
| (novo, L-01 da #8) | `resolveDispute.t.sol:test_GivenDeliveryTokenBlocksTheBuyer`: `settle` reverte, disputa com `Refund` resolve, vendedor retira |

As invariantes do núcleo com handler que mistura todos os caminhos (I-C4, I-C5, I-C13, I-C16, I-C18) ficam com a #10.

## Satélites e governança

| Requisito | Função | Caminho (nó) | Resultado esperado | Teste previsto | Invariante / ameaça |
| --- | --- | --- | --- | --- | --- |
| D76 | `BrlToken` transferências | `transfer`, `transferFrom`, `approve`; `_update` com `from` e `to` ≠ 0 | `TransferDisabled` | **implementados:** `test_RevertWhen_Transfer`, `test_RevertWhen_TransferFrom`, `test_RevertWhen_Approve`, `test_RevertWhen_UpdateMovesTokensBetweenTwoAccounts` (harness), `testFuzz_RevertWhen_AnyTransfer`, `invariant_ForbiddenRoutesAlwaysRejected` | I-C14 |
| D82 | `BrlToken.mint`, `burn` | não escrow | `NotEscrow` | **implementados:** `test_RevertWhen_CallerNotRegisteredEscrow` (mint e burn), `testFuzz_RevertWhen_MintByNonEscrow`, `invariant_OutsidersNeverHoldBrl` | T39 |
| D76 | `BrlToken` | soma dos saldos | `totalSupply` = soma dos saldos dos escrows | **implementado:** `invariant_SupplyEqualsSumOfEscrowBalances` | I-C14 |
| D80, D83, D104 | `BrlToken` | metadados; `mint(0)` | `BRL`, 6 casas; `InvalidAmount` | **implementados:** `test_Initialize_SetsMetadata`, `test_RevertWhen_AmountZero` | — |
| D26, D104 | `ReceivableNFT` (3 rotas + mint) | KYC do destino | `RecipientNotVerified` | **implementados:** `test_RevertWhen_RecipientNotVerified` (as 3 rotas), `test_RevertWhen_SellerNotVerified` (mint), `testFuzz_TransferRules`, `invariant_AssignmentRulesAlwaysHold` | I-C8 |
| D60, PROP-38 | `ReceivableNFT` | trava do escrow (disputa, 3 dias, carência) | `ReceivableLocked` | **implementado no NFT:** `test_RevertGiven_ReceivableLocked` (as 3 rotas); o cálculo da janela, `testFuzz_ReceivableLockWindow`, fica com o Escrow (#8) | I-C7 |
| D91 | `ReceivableNFT` | pausa | `EnforcedPause` | **implementado:** `test_RevertGiven_SystemPaused` (as 3 rotas) | — |
| D7, D72 | `ReceivableNFT.mint`, `burn` | escrow registrado e dono do token | `NotEscrow`; `tokenId = escrowId` | **implementados:** `test_RevertWhen_CallerNotRegisteredEscrow`, `test_RevertWhen_CallerNotTokenEscrow`, `test_RevertWhen_CloneEscrowWithSameIdBurnsOrMints`, `testFuzz_Mint_TokenIdIsEscrowId`, `invariant_ReceivableBoundToItsDeal` | T29 |
| D104 | `ReceivableNFT` | reentrância pelo `onERC721Received` | nova cessão passa pelas mesmas regras | **implementados:** `test_Reentrancy_NestedTransferFollowsRules`, `test_Reentrancy_NestedTransferToVerifiedIsOrdinary` | — |
| D72, D104 | `IdentityRegistry` | expiração | `isVerified` falso sem tx | `test_Kyc_ExpiresNaturally` | — |
| D91 | `IdentityRegistry.revokeKyc` | pausa | revogação liberada | `test_RevokeKyc_WorksWhilePaused` | T37 |
| D73, D104 | `AuditAnchor.anchor` | C03 = Não | `NonSequentialAnchor` | `test_RevertWhen_AnchorGap`, `test_RevertWhen_AnchorRepeated` (**implementados**, mais `invariant_RangesContiguousWithoutGapOrOverlap`) | I-O8, T21 |
| D41, D68 | `pause` / `unpause` | assimetria | pausa imediata; despausa só via timelock | `test_Pause_ByPauserImmediately`, `test_Unpause_OnlyThroughTimelock` | T16 |
| D94 | `unpause` | E01 | `accumulatedPause` cresce | `test_Unpause_AccumulatesPausedTime` | — |
| D69 | `setFeeBps` | C02 = Não | `FeeAboveMax` | `test_RevertWhen_FeeAboveMax` | I-C3 |
| D64 | `setFeeBps` | — | negociação aberta mantém a taxa | `test_FeeChange_DoesNotAffectOpenEscrow` | — |
| D102 | `setDeliveryAssetAllowed` | C02 = Não | `InvalidAsset` | `test_RevertWhen_AllowBrlAsDelivery` | — |
| D101 | `AccessManager` | `grantDelay` | papel concedido só vale depois de 48 h | `test_GrantedRole_InactiveUntilDelay`; `test_RevokeRole_Immediate` | T16 |
| D20, D97 | `upgrade` (Beacon) | C07 = Não | `OwnableUnauthorizedAccount` | `test_RevertWhen_BeaconUpgradeNotTimelock` | T30 |
| D122 | `upgrade` (Beacon de um grupo) | E01 | outros grupos mantêm a implementação | `test_UpgradeGroup_DoesNotAffectOtherGroups` | I-C19, T52 |
| D122, PROP-36 | `createGroup` | I02 | beacon com dono Timelock; implementação desta factory | `test_CreateGroup_DeploysBeaconOwnedByTimelock`, `test_RevertWhen_CreateGroupWithForeignImplementation` | T30 |
| D122 | `setActiveGroup` | C03, C04 = Não | `UnknownGroup`, `GroupAlreadyActive` | `test_RevertWhen_SetActiveGroupUnknown` | — |
| PROP-32 | `setSettlementHold` | C01 = Não | `InvalidSettlementHold` | `test_RevertWhen_SettlementHoldOutOfBounds` | — |

**Governança da factory implementada (issue #7):** `test_Pause_ByPauserImmediately` → `pause.t.sol:test_GivenSystemNotPaused`;
`test_Unpause_OnlyThroughTimelock` → `unpause.t.sol:test_RevertWhen_CallerNotTimelock`;
`test_Unpause_AccumulatesPausedTime` → `unpause.t.sol:test_GivenSystemPaused`; `test_RevertWhen_FeeAboveMax`,
`test_FeeChange_DoesNotAffectOpenEscrow` (`test_WhenFeeWithinMax_OpenEscrowsKeepTheirFee`),
`test_RevertWhen_AllowBrlAsDelivery` (`test_RevertWhen_AssetInvalid`), `test_RevertWhen_SettlementHoldOutOfBounds`
(`test_RevertWhen_HoldOutOfBounds`) em `settings.t.sol`; `test_RevertWhen_BeaconUpgradeNotTimelock`,
`test_UpgradeGroup_DoesNotAffectOtherGroups` (`test_WhenGroupExistsAndIsNotActive`),
`test_CreateGroup_DeploysBeaconOwnedByTimelock` (`test_WhenImplementationValid`),
`test_RevertWhen_CreateGroupWithForeignImplementation` (`test_RevertWhen_ImplementationInvalid`) e
`test_RevertWhen_SetActiveGroupUnknown` (`test_RevertWhen_GroupUnknown`) em `groups.t.sol`. As linhas do
`AccessManager` (D101) e do deploy (D93, D96, D118) ficam com a #12.
| D118 | `deploy` | C06 | factory pausada até a verificação | `test_Deploy_FactoryStartsPaused` | T49 |
| D102 | `upgrade` (UUPS) | I08 falha | upgrade inteiro reverte | `test_Upgrade_RevertsWhenReinitializerFails` | — |
| D72 | upgrade | storage layout | layout compatível | checagem de layout no CI | — |
| D93, D96 | `deploy` | C02, C03 | endereços previstos; ninguém com admin | `test_Deploy_AddressesMatchPrediction`, `test_Deploy_BootstrapRenounced` | T25 |

## Invariantes com handler (Foundry)

| Invariante | Handler (ações aleatórias) |
| --- | --- |
| I-C1, I-C2, I-C5, I-C16 | criar, emitir BRL, depositar, atestar, liquidar, disputar, decidir, reembolsar, **reverter**, retirar, avançar o tempo, pausar e despausar |
| I-C17, I-C18 | as anteriores com carência curta e longa e `reversePayment` em qualquer momento |
| I-C19 | criar grupos, trocar o ativo, criar negociações em grupos diferentes e fazer upgrade de um grupo |
| I-C7, I-C8 | as anteriores mais cessões do NFT entre contas com e sem KYC |
| I-C14, I-C15 | as anteriores mais tentativas de transferência de BRL |
| I-C14 (só o token, **implementado**) | `BrlTokenHandler`: mint e burn de três escrows, transferências, aprovações, mint de conta de fora e burn acima do saldo |
