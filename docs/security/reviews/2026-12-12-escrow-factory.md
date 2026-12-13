# Revisão de segurança do diff: EscrowFactory (issue #7)

| Item | Valor |
| --- | --- |
| Repositório e branch | `smart-escrow-contracts`, `feat/escrow-factory` (a partir de `48c7532`) |
| Issue | #7, `[ADR-0002] - EscrowFactory` (marco M3 Núcleo) |
| Método | `differential-review`: triagem por risco, leitura de todo o diff e das bibliotecas usadas (ECDSA, SignatureChecker, BeaconProxy, UpgradeableBeacon, Pausable, ReentrancyGuard 5.7.0), modelo de atacante por função, provas em teste, teste de mutação manual |
| Revisor | Claude, numa etapa separada da implementação; aprovação no PR |
| Confiança | alta para a factory; a integração com o `Escrow` real só é provada na #8 (aqui a implementação é um mock que grava o snapshot e faz o mint do recebível) |

## Triagem

| Arquivo | Risco | Motivo |
| --- | --- | --- |
| `src/EscrowFactory.sol` | **crítico** | porta de entrada de toda negociação: assinatura do voucher, aceite do vendedor, KYC, CREATE2, grupos de implementação, pausa global lida por todos os contratos |
| `src/interfaces/IEscrowFactory.sol` | baixo | erro `InvalidAccount` |
| `test/**`, `docs/lld/**` | baixo | testes, mocks, árvores BTT, LLD e o vetor EIP-712 |

## Superfície externa conferida

Mudam estado: `createEscrow` (comprador), `revokeVoucher` (`TERMS_APPROVER`), `pause` (`PAUSER`), `unpause`,
`setFeeBps`, `setDeliveryAssetAllowed`, `createGroup`, `setActiveGroup`, `setSettlementHold` e `upgradeToAndCall`
(Timelock), `initialize` e `setAuthority`. As chamadas externas do `createEscrow`, em ordem:
- `AccessManager.hasRole` (view);
- `isValidSignature` do vendedor, por STATICCALL via `SignatureChecker`;
- `IdentityRegistry.isVerified` (view);
- CREATE2 do `BeaconProxy`, cujo constructor lê o beacon;
- `Escrow.initialize`, que chama `ReceivableNFT.mint`.

O voucher é marcado `Used` **antes** do CREATE2, e a função é `nonReentrant`.

## Modelo de atacante

| Atacante | Objetivo | Por que não consegue | Prova |
| --- | --- | --- | --- |
| Front-runner | copiar voucher e assinaturas do mempool | só `msg.sender == v.buyer` cria (D46) | `test_RevertWhen_CallerNotBuyer` |
| Qualquer conta | voucher forjado ou alterado | o digest cobre todos os campos; o signatário precisa ter `TERMS_APPROVER` com atraso zero **agora** | `test_RevertWhen_ApproverSignatureInvalid` (quatro variantes), `testFuzz_HashVoucher_MatchesExplicitEncoding` |
| Qualquer conta | maleabilidade ECDSA | `tryRecover` rejeita `s` alto | `test_RevertWhen_ApproverSignatureHighS` |
| Qualquer conta | replay em outra rede ou outra factory | domínio com `chainId` e `verifyingContract` | `test_RevertWhen_VoucherReplayedOnOtherChain`, `test_RevertWhen_VoucherReplayedOnOtherFactory` |
| Comprador | criar a mesma negociação duas vezes, ou de voucher revogado | `voucherStatus` checado e gravado antes da criação; CREATE2 também colidiria | `test_RevertGiven_VoucherUsed`, `test_RevertGiven_VoucherRevoked`, `invariant_ForbiddenCreationsNeverSucceed` |
| Comprador | criar sem o aceite do vendedor | aceite EIP-712 por ECDSA (EOA) ou ERC-1271 (smart account) | `test_RevertWhen_SellerSignatureInvalid`, `test_WhenSellerIsASmartAccount` |
| Smart account do vendedor | reentrar pela `isValidSignature` | STATICCALL: qualquer escrita reverte; além disso, `nonReentrant` | `test_Reentrancy_SellerAccountCannotReenter` |
| Comprador | negociação com parte sem KYC ou árbitro sem papel | `isVerified` das duas partes e `ARBITER` com atraso zero | `test_RevertWhen_APartyNotVerified` (cada parte isolada), `test_RevertWhen_ArbiterNotAuthorized` |
| Comprador | escolher um grupo com defeito conhecido | o `groupId` é assinado no voucher e precisa ser o ativo | `test_RevertWhen_GroupNotActive` |
| Qualquer conta durante um incidente | criar negociação com o sistema pausado | `whenNotPaused` | `test_RevertGiven_SystemPaused`, invariante |
| Safe (`PAUSER`) comprometido | despausar ou mudar regras | despausa e governança só pelo Timelock (48 h) | `test_RevertWhen_CallerNotTimelock` (unpause), `settings.t.sol`, `groups.t.sol` |
| Governança por engano | criar grupo com a implementação errada | `FACTORY() == this` **e** `VERSION() > 0` | `test_RevertWhen_ImplementationInvalid` (cinco candidatos) |
| Qualquer conta | trocar a implementação de um grupo | o beacon é do Timelock; ninguém mais faz `upgradeTo` | `test_RevertWhen_BeaconUpgradeNotTimelock` |
| Front-runner no deploy | inicializar antes da plataforma | proxy inicializado no constructor; implementação com `_disableInitializers` | `test_RevertWhen_InitializeOnImplementation`, `test_RevertWhen_InitializeTwice` |

**Teste de mutação** (cada regra removida isoladamente; código restaurado depois):

| Mutação | Testes que falharam |
| --- | --- |
| sem `whenNotPaused` no `createEscrow` | `test_RevertGiven_SystemPaused` e `invariant_ForbiddenCreationsNeverSucceed` |
| sem a checagem do status do voucher | `test_RevertGiven_VoucherUsed`, `test_RevertGiven_VoucherRevoked` e a invariante |
| sem o `hasRole(TERMS_APPROVER)` | `test_RevertWhen_ApproverSignatureInvalid`, `test_RevertWhen_VoucherReplayedOnOtherChain` |
| sem o KYC das partes | `test_RevertWhen_APartyNotVerified`. Antes da mutação, o teste revogava primeiro o vendedor, e o NFT pegava o caso por outro erro; o comprador sem KYC não estava isolado. O teste foi corrigido para separar os dois casos |

## Achados

| Id | Severidade | Achado | Destino |
| --- | --- | --- | --- |
| L-01 | Baixa | `createGroup` aceitava qualquer contrato com `FACTORY() == this`. As implementações do `BrlToken`, do `ReceivableNFT` e do `IdentityRegistry` também expõem esse getter, e um erro de governança criaria um grupo inutilizável | **corrigido nesta entrega**: exige também `VERSION() > 0` (PROP-37); `test_RevertWhen_ImplementationInvalid` cobre o proxy do `BrlToken` |
| I-01 | Informativa | A pausa do deploy (D118) entra em `accumulatedPause` | sem efeito: nenhuma disputa existe antes do primeiro `unpause`; documentado no catálogo de storage |
| I-02 | Informativa | `predictEscrowAddress` reverte `UnknownGroup` para grupo inexistente (o LLD não dizia) | escolha da implementação: evita devolver um endereço calculado com beacon zero |
| I-03 | Informativa | `createEscrow` depende do código do `Escrow` (`initialize`) e do mint do NFT, chamados depois do registro | coberto pelo mock nesta entrega; a #8 prova com o `Escrow` real e as invariantes do núcleo (#10) |
| I-04 | Informativa | Supressões com justificativa na linha: `reentrancy-events` (eventos depois da checagem do `AccessManager` ou do `initialize` sob `nonReentrant`), `unsafe-typecast` (`uint64(block.timestamp)`), Slither `unused-return` (terceiro valor do `tryRecover`), `too-many-digits` (código de criação do `BeaconProxy`) e `unimplemented-functions` (falso positivo no `paused()` sobrescrito) | aceitas |
| I-05 | Informativa | Nas revisões anteriores, o comando local `slither … \| grep; echo $?` media o código de saída do `grep`, não o do Slither. O CI roda o Slither sem pipe e passou em todos os PRs, então nada passou sem verificação | corrigido no procedimento: o código de saída do Slither é lido sem pipe |
| I-06 | Informativa | `bulloak check` não rodou (sem `cargo` no sandbox) | mesmo encaminhamento das revisões anteriores |

Nenhum achado alto ou médio. L-01 corrigido.

## Divergências do LLD

- Modificadores na ordem `nonReentrant`, `whenNotPaused` (o lint exige a guarda primeiro); diagrama atualizado.
- `createGroup` exige `VERSION() > 0` (L-01); `escrow-groups.md` atualizado.
- `predictEscrowAddress` reverte para grupo desconhecido (I-02).
- Removendo um ativo da allowlist, o evento sai com `None`, e não com o padrão passado.
- `hashSellerAcceptance`, `VOUCHER_TYPEHASH`, `SELLER_ACCEPTANCE_TYPEHASH` e os quatro endereços imutáveis
  expostos como views, para o backend conferir; vetor fixo em `docs/lld/eip712.md`.

## Gates (sandbox)

| Gate | Resultado |
| --- | --- |
| `forge fmt --check`, `forge lint --deny warnings` | PASS |
| `FOUNDRY_PROFILE=ci forge test` | 215 testes passando (75 da factory, incluindo 2 invariantes com cerca de 16 mil chamadas) |
| `forge coverage` (`src/EscrowFactory.sol`) | 100% de linhas, statements, branches e funções |
| `slither --fail-low` (código de saída lido sem pipe) | exit 0; só os informativos `assembly` e de nomenclatura |
| Diagramas de `docs/` | 29 PASS |
