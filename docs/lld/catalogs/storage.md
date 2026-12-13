# Catálogo de storage

> Status: **PROPOSED**. Todos os contratos atualizáveis usam storage em namespace **ERC-7201** (D72, PROP-01). O id
> do namespace segue o padrão `smartescrow.storage.<Contrato>`; o slot é calculado pela fórmula do ERC-7201 na
> implementação. Storage herdado do OpenZeppelin (`Initializable`, `AccessManagedUpgradeable`, `ERC20Upgradeable`,
> `ERC721Upgradeable`, `EIP712Upgradeable`, `PausableUpgradeable`, `ReentrancyGuard`) fica nos namespaces da
> própria biblioteca, a conferir na versão fixada (OPEN-01).
>
> **Regra de upgrade:** campo novo só no fim da struct do namespace; nunca remover, reordenar nem mudar tipo.
> Verificar com a checagem de storage layout do OpenZeppelin Foundry Upgrades antes de cada upgrade.
>
> Nenhum campo guarda dado pessoal: só endereços, compromissos (HMAC) e valores (D43).

## EscrowFactory: `smartescrow.storage.EscrowFactory`

| Campo | Tipo | Unidade | Inicial | Escrito por | Lido por | Sensibilidade |
| --- | --- | --- | --- | --- | --- | --- |
| `beaconOf` | `mapping(uint32 => address)` | — | grupo 1 no `initialize` | `initialize`, `createGroup` | `createEscrow`, `predictEscrowAddress`, `setActiveGroup` | público |
| `groupCount` | `uint32` | — | 1 | `initialize`, `createGroup` | `createGroup` | público |
| `activeGroupId` | `uint32` | — | 1 | `initialize`, `setActiveGroup` | `createEscrow` (D122) | público |
| `feeBps` | `uint16` | bps | 100 (D65) | `initialize`, `setFeeBps` | `createEscrow` (snapshot, D64) | público |
| `settlementHold` | `uint32` | segundos | 5 dias (D133) | `initialize`, `setSettlementHold` | `createEscrow` (snapshot) | público |
| `deliveryAssets` | `mapping(address => AssetStandard)` | — | vazio | `setDeliveryAssetAllowed` | `createEscrow` | público |
| `groupOf` | `mapping(address => uint32)` | — | vazio (0 = não é escrow) | `createEscrow` | `isEscrow` (NFT, BRL, indexer), `groupOf` | público |
| `voucherStatus` | `mapping(bytes32 => VoucherStatus)` (`Unused`, `Used`, `Revoked`) | — | `Unused` | `createEscrow`, `revokeVoucher` | `createEscrow`, `voucherStatus` | público |
| `paused` (via `PausableUpgradeable`) | `bool` | — | `false` | `pause`, `unpause` | todos os contratos (D68) | público |
| `pausedAt` | `uint64` | segundos | 0 | `pause` | `totalPausedDuration()` | público |
| `accumulatedPause` | `uint64` | segundos | 0 | `unpause` (soma `now - pausedAt`) | `totalPausedDuration()` (D94) | público |

`totalPausedDuration()` = `accumulatedPause` + (`paused ? now - pausedAt : 0`).

**Implementado** (issue #7). Slot do namespace: `0x521122ece98cf0fb5651e2417dcd4b0a810dbe09c5f23774d12faf16f6df3b00`
(fórmula do ERC-7201, conferida por `test_Storage_UsesErc7201Namespace`). Ordem dos campos na struct, que vale como
layout: `beaconOf` (slot + 0); `groupCount`, `activeGroupId`, `feeBps`, `settlementHold` empacotados no slot + 1;
`deliveryAssets` (+ 2); `groupOf` (+ 3); `voucherStatus` (+ 4); `pausedAt` e `accumulatedPause` empacotados no + 5.
`paused` fica no namespace do `PausableUpgradeable`; o nome e a versão do EIP-712, no do `EIP712Upgradeable`; a trava
do `nonReentrant`, no slot fixo do `ReentrancyGuard` (stateless no OZ 5.7). A pausa do deploy (D118) também conta
como tempo pausado; nenhuma negociação existe nesse período, então isso não muda nenhum prazo.

Endereços fixos (`receivableNft`, `identityRegistry`, `brlToken`, `timelock`) são **imutáveis na implementação** da
factory (PROP-22): leitura sem SLOAD, e trocá-los só é possível por upgrade com timelock. O `timelock` imutável é o
dono de todo beacon criado pela factory (PROP-36).

Nada foi implantado ainda, então `beacon` e `isEscrow` (da versão anterior do LLD) são substituídos por `beaconOf`,
`groupCount`, `activeGroupId` e `groupOf` **sem migração**. Depois do primeiro deploy, valem as regras de upgrade
acima.

## Escrow: `smartescrow.storage.Escrow` (uma instância por negociação)

| Campo | Tipo | Unidade | Inicial | Escrito por | Lido por | Sensibilidade |
| --- | --- | --- | --- | --- | --- | --- |
| `escrowId` | `bytes32` | — | voucher | `initialize` | eventos, NFT | público |
| `buyer`, `seller` | `address` | — | voucher | `initialize` | guardas de chamador | público |
| `arbiter` | `address` | — | voucher | `initialize`, `reassignArbiter` | `resolveDispute` | público |
| `termsCommitment` | `bytes32` | HMAC | voucher | `initialize` | eventos | público (compromisso, D43) |
| `payment` | `Counterpart` | BRL, 6 casas | voucher | `initialize`, `fundPayment` | `settle`, `refund` | público |
| `delivery` | `Counterpart` | token ou tokenId | voucher | `initialize`, `depositDelivery`, `attest` | `settle`, `refund` | público |
| `deadline` | `uint64` | segundos (timestamp) | voucher | `initialize` | guardas de tempo (PROP-06) | público |
| `feeBps` | `uint16` | bps | factory (snapshot, D64) | `initialize` | `settle` | público |
| `settlementHold` | `uint32` | segundos | factory (snapshot, D133) | `initialize` | `settle`, `resolveDispute`, `isReceivableTransferLocked` | público |
| `paymentFundedAt` | `uint64` | segundos (timestamp) | 0 | `fundPayment` | `settle`, `resolveDispute`, `settlementReleaseAt()` | público |
| `state` | `State` | — | `Active` | todas as transições | todas as guardas | público |
| `heldNetAmount` | `uint256` | BRL, 6 casas | 0 | `settle` (retenção) | `releaseHeldPayment` | público |
| `disputeOpenedAt` | `uint64` | segundos | 0 | `openDispute` | `resolveDispute`, `refund` | público |
| `pauseAtDisputeOpen` | `uint64` | segundos | 0 | `openDispute` (fotografa `factory.totalPausedDuration()`) | `arbitrationEndsAt()` (D94) | público |
| `disputeOpenedBy` | `address` | — | 0 | `openDispute` | eventos | público |
| `disputeReasonCommitment` | `bytes32` | HMAC | 0 | `openDispute` | eventos | público |
| `deliveryReturnPending` | `bool` | — | `false` | `_refund` (`true`), `withdrawReturnedDelivery` (`false`) | `withdrawReturnedDelivery` (D99) | público |

**Implementado** (issue #8). Slot do namespace: `0x33a7b08e27c924fefb6cd4c55bee4d4ed0042ba4d09b0b8991a44ee2960dde00`
(fórmula do ERC-7201, conferida por `test_Storage_UsesErc7201Namespace`). A ordem dos campos na struct
`EscrowStorage` é o layout do beacon, e vale para todas as versões da implementação: `escrowId`, `buyer`, `seller`,
`arbiter`, `termsCommitment`, `payment`, `delivery`, `deadline`, `feeBps`, `settlementHold`, `paymentFundedAt`,
`state`, `heldNetAmount`, `disputeOpenedAt`, `pauseAtDisputeOpen`, `disputeOpenedBy`, `disputeReasonCommitment`,
`deliveryReturnPending`. Os campos de disputa já estão na struct desde a #8, embora só a #9 os escreva. Storage
herdado: `Initializable` e o slot fixo do `ReentrancyGuard`.

`arbitrationEndsAt()` (view, proposta) = `disputeOpenedAt + ARBITRATION_PERIOD + (factory.totalPausedDuration() -
pauseAtDisputeOpen)`: o prazo de 24 dias anda só enquanto o sistema não está pausado.

`settlementReleaseAt()` (view, proposta) = `paymentFundedAt == 0 ? 0 : paymentFundedAt + settlementHold`. Ao
contrário da arbitragem, a carência **não** desconta a pausa (PROP-32).

`reversalCommitment` não é gravado: vai só no evento `PaymentReversed` (a trilha fica no log, como os outros
compromissos de motivo).

Endereços fixos imutáveis na implementação do `Escrow` (PROP-22): `FACTORY`, `ACCESS_MANAGER`, `BRL_TOKEN`,
`RECEIVABLE_NFT`, `IDENTITY_REGISTRY`, `TIMELOCK`. Como ficam no bytecode da implementação, valem para todos os
proxies e só mudam com upgrade do Beacon.

## BrlToken: storage do `ERC20Upgradeable`

Nenhum campo próprio. `FACTORY` imutável na implementação.

Saldos e oferta ficam no namespace do OpenZeppelin `openzeppelin.storage.ERC20`
(`0x52c63247e1f47db19d5ce0460030c497f067ca4cebf71ba98eeadabe20bace00`): `_balances` no slot + 0 e `_totalSupply` no
slot + 2, conferidos por `test_Storage_UsesErc20Namespace`. `_allowances` (slot + 1) nunca é escrito, porque
`approve` reverte. Storage herdado: `AccessManagedUpgradeable` e `Initializable`.

## ReceivableNFT: `smartescrow.storage.ReceivableNFT`

Slot do namespace: `0xc21afa408d07e5ba7f8ecb3d01c4dfe117b2e59c5d6c6a7bde334eff3fefea00` (fórmula do ERC-7201,
conferida por `test_Storage_UsesErc7201Namespace`).

| Campo | Tipo | Inicial | Escrito por | Lido por |
| --- | --- | --- | --- | --- |
| `escrowOf` | `mapping(uint256 => address)` | vazio | `mint` (grava), `burn` (apaga) | `_update` (trava), `burn` (dono do token), `escrowOf` |

`FACTORY` e `IDENTITY_REGISTRY` imutáveis na implementação. Storage herdado: `ERC721Upgradeable` (namespace
`openzeppelin.storage.ERC721`), `AccessManagedUpgradeable` e `Initializable`.

## IdentityRegistry: `smartescrow.storage.IdentityRegistry`

Slot do namespace: `0x5d4d2bf0e685c4c16d0c1594f1baf8b38ff5d1a3914d3d7ba0aa966956c5c100` (fórmula do ERC-7201, conferida
por `test_Storage_UsesErc7201Namespace`).

| Campo | Tipo | Unidade | Escrito por | Lido por |
| --- | --- | --- | --- | --- |
| `validUntil` | `mapping(address => uint64)` | segundos | `setKyc`, `revokeKyc` | `isVerified` (factory, escrow, NFT) |

`FACTORY` imutável na implementação (endereço previsto no deploy, D162), para consultar a pausa global (D68).
Storage herdado: `AccessManagedUpgradeable` (namespace `openzeppelin.storage.AccessManaged`) e `Initializable`.

## AuditAnchor: `smartescrow.storage.AuditAnchor`

Slot do namespace: `0x1ecb8e9dee802e0f375bf31d3508f4396b3ce54a89a18a0998481549ae789100` (fórmula do ERC-7201,
conferida por `test_Storage_UsesErc7201Namespace`).

| Campo | Posição | Tipo | Escrito por | Lido por |
| --- | --- | --- | --- | --- |
| `lastToSeq` | slot + 0 | `uint64` | `anchor` | `anchor` (sequência, D73), `AuditVerifier` |
| `rootOf` | slot + 1 | `mapping(uint64 => bytes32)` (chave = `toSeq`) | `anchor` | `AuditVerifier` |

Sem endereços imutáveis. Storage herdado: `AccessManagedUpgradeable` e `Initializable`.
