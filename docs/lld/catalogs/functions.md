# Catálogo de funções e ABI

> Status: **PROPOSED**. Assinaturas, nomes e tipos são propostas deste LLD; nenhuma está aprovada. Seletores serão
> calculados com `cast sig` quando a ABI for congelada. Versão do OpenZeppelin ainda em aberto (OPEN-01): funções
> herdadas citadas aqui precisam ser conferidas na versão fixada.
>
> Pausa (PROP-21): **B** = bloqueada pela pausa global da factory (D68); **L** = liberada durante a pausa; **—** =
> view ou sem efeito.

## Tipos compartilhados (proposta)

```solidity
enum State { Active, Ready, Disputed, PaymentHeld, Settled, Refunded }
enum CounterpartKind { OnChain, OffChain }
enum AssetStandard { None, ERC20, ERC721 }
enum Outcome { DeliveryFulfilled, Refund }
enum RefundReason { DeadlinePassed, ArbiterDecision, ArbitrationExpired, PaymentReversed } // PaymentReversed: D135

struct Counterpart {            // PROP-02: dois campos fixos no Escrow (payment, delivery)
    CounterpartKind kind;
    AssetStandard standard;     // payment: sempre ERC20 (BrlToken); delivery: ERC20, ERC721 ou None (off-chain)
    address asset;              // BrlToken no payment; token da allowlist na entrega on-chain
    uint256 amountOrId;         // valor (6 casas, múltiplo de 1e4, PROP-17) ou tokenId do ERC-721
    bool fulfilled;
    bytes32 evidenceCommitment; // só off-chain (attest)
}

struct Voucher {                // EIP-712, assinado por TERMS_APPROVER (D24, D46, D56, D64)
    bytes32 escrowId;           // salt do CREATE2 e tokenId do NFT (D72)
    address buyer;              // smart account; deve ser msg.sender (D46)
    address seller;             // smart account; assina o aceite (D74)
    address arbiter;            // papel ARBITER (D56)
    bytes32 termsCommitment;    // HMAC dos termos (D43)
    uint256 paymentAmount;      // BRL, 6 casas, múltiplo de 1e4
    CounterpartKind deliveryKind;
    AssetStandard deliveryStandard;
    address deliveryAsset;
    uint256 deliveryAmountOrId;
    uint64 deadline;            // prazo para cumprir (D51)
    uint64 voucherDeadline;     // validade do voucher (D61)
    uint32 groupId;             // grupo de implementação; precisa ser o ativo (D122, PROP-33)
}
// Aceite do vendedor (D74): EIP-712 SellerAcceptance { bytes32 escrowId; bytes32 termsCommitment; }
```

## EscrowFactory (UUPS, D21)

| Assinatura | Vis. | Mut. | Chamador | Pausa | Fluxo | Status |
| --- | --- | --- | --- | --- | --- | --- |
| `constructor(address receivableNft, address identityRegistry, address brlToken, address timelock)` — imutáveis (PROP-22) e `_disableInitializers()` | — | — | deploy da implementação (n11) | — | `flows/deploy/` | IMPLEMENTED |
| `initialize(address accessManager, address escrowImplementation, uint16 feeBps, uint32 settlementHold)` — cria o grupo 1 e nasce pausada (D118, D122) | external | nonpayable | deploy (uma vez) | — | `flows/deploy/` | IMPLEMENTED |
| `createEscrow(Voucher calldata v, bytes calldata approverSig, bytes calldata sellerSig) returns (address escrow)` | external | nonpayable | comprador (`msg.sender == v.buyer`) | B | `flows/escrow-factory/create-escrow` | IMPLEMENTED |
| `revokeVoucher(bytes32 escrowId)` | external | nonpayable | `TERMS_APPROVER` (D66) | L | `flows/escrow-factory/revoke-voucher` | IMPLEMENTED |
| `pause()` | external | nonpayable | `PAUSER` = Safe, sem atraso (D41, D68) | — | `flows/governance/pause` | IMPLEMENTED |
| `unpause()` | external | nonpayable | Timelock, com atraso (D41) | — | `flows/governance/unpause` | IMPLEMENTED |
| `setFeeBps(uint16 newFeeBps)` | external | nonpayable | Timelock; `newFeeBps <= MAX_FEE_BPS` (D69) | L | `flows/governance/set-fee` | IMPLEMENTED |
| `setDeliveryAssetAllowed(address asset, AssetStandard standard, bool allowed)` | external | nonpayable | Timelock (D47) | L | `flows/governance/set-asset` | IMPLEMENTED |
| `createGroup(address implementation) returns (uint32 groupId)` | external | nonpayable | Timelock (D122) | L | `flows/governance/escrow-groups` | IMPLEMENTED |
| `setActiveGroup(uint32 groupId)` | external | nonpayable | Timelock (D122) | L | `flows/governance/escrow-groups` | IMPLEMENTED |
| `setSettlementHold(uint32 newHold)` | external | nonpayable | Timelock (D133) | L | `flows/governance/set-settlement-hold` | IMPLEMENTED |
| `predictEscrowAddress(bytes32 escrowId, uint32 groupId) returns (address)` — reverte `UnknownGroup` para grupo inexistente | external | view | qualquer | — | — | IMPLEMENTED |
| `isEscrow(address account) returns (bool)` — `groupOf[account] != 0` | external | view | qualquer (NFT, BRL, indexer) | — | — | IMPLEMENTED |
| `groupOf(address)` · `beaconOf(uint32)` · `groupCount()` · `activeGroupId()` · `settlementHold()` · `deliveryAssets(address)` · `totalPausedDuration()` | external | view | qualquer (indexer: CREATE2 por grupo) | — | — | IMPLEMENTED |
| `voucherStatus(bytes32 escrowId) returns (uint8)` | external | view | qualquer | — | — | IMPLEMENTED |
| `hashVoucher(Voucher calldata v) returns (bytes32)` · `hashSellerAcceptance(bytes32 escrowId, bytes32 termsCommitment) returns (bytes32)` | external | view | backend (o mesmo digest do signer; vetor fixo em `eip712.md`) | — | — | IMPLEMENTED |
| `VOUCHER_TYPEHASH()` · `SELLER_ACCEPTANCE_TYPEHASH()` · `RECEIVABLE_NFT()` · `IDENTITY_REGISTRY()` · `BRL_TOKEN()` · `TIMELOCK()` | external | view | qualquer | — | — | IMPLEMENTED |
| `paused() returns (bool)` · `feeBps() returns (uint16)` · `MAX_FEE_BPS() returns (uint16)` | external | view | qualquer | — | — | IMPLEMENTED |
| `upgradeToAndCall(address, bytes)` (herdada, UUPS) | external | payable | Timelock via `_authorizeUpgrade` | — | `flows/governance/upgrade` | IMPLEMENTED |
| `eip712Domain()` (herdada, ERC-5267) | external | view | qualquer | — | — | IMPLEMENTED |

## Escrow (implementação do Beacon; uma instância por negociação, D20)

| Assinatura | Vis. | Mut. | Chamador | Estados | Pausa | Fluxo | Status |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `constructor(address factory, address accessManager, address brlToken, address receivableNft, address identityRegistry, address timelock)` — seis imutáveis (PROP-22) e `_disableInitializers()` | — | — | deploy da implementação (n10) | — | — | `flows/deploy/` | IMPLEMENTED |
| `initialize(Voucher calldata v, uint16 feeBpsSnapshot, uint32 settlementHoldSnapshot)` | external | nonpayable | só a factory, na tx do CREATE2 | — → `Active` | — | `flows/escrow/initialize` | IMPLEMENTED |
| `fundPayment(bytes32 pixRefCommitment)` | external | nonpayable | `BRL_MINTER` via `hasRole`, atraso zero (D62, D81) | `Active` | B | `flows/escrow/fund-payment` | IMPLEMENTED |
| `depositDelivery()` | external | nonpayable | vendedor; entrega on-chain (PROP-16, PROP-20) | `Active` | B | `flows/escrow/deposit-delivery` | IMPLEMENTED |
| `attest(bytes32 evidenceCommitment, uint256 declaredAmount)` | external | nonpayable | `ATTESTOR` (D40, D50); entrega off-chain | `Active` | B | `flows/escrow/attest` | IMPLEMENTED |
| `settle()` — só depois da carência (D133) | external | nonpayable | `SETTLER`, comprador, vendedor ou detentor do NFT (D53) | `Ready` → `Settled` ou `PaymentHeld` | B | `flows/escrow/settle` | IMPLEMENTED |
| `reversePayment(bytes32 reversalCommitment)` — MED (D135) | external | nonpayable | `PAYMENT_REVERSER` via `hasRole`, atraso zero | `Active`, `Ready`, `Disputed` com pagamento → `Refunded` | B (PROP-34) | `flows/escrow/reverse-payment` | IMPLEMENTED |
| `releaseHeldPayment()` | external | nonpayable | qualquer (D73) | `PaymentHeld` → `Settled` | B | `flows/escrow/release-held-payment` | IMPLEMENTED |
| `openDispute(bytes32 reasonCommitment)` | external | nonpayable | comprador ou vendedor | `Active`, `Ready` → `Disputed` | B | `flows/escrow/open-dispute` | IMPLEMENTED |
| `resolveDispute(Outcome outcome)` | external | nonpayable | árbitro da negociação com `ARBITER` (D67) | `Disputed` | B | `flows/escrow/resolve-dispute` | IMPLEMENTED |
| `reassignArbiter(address newArbiter)` | external | nonpayable | Timelock (D71) | `Disputed` | L | `flows/escrow/reassign-arbiter` | IMPLEMENTED |
| `refund()` | external | nonpayable | qualquer | `Active` após deadline; `Disputed` após 24 dias (D51, D54) | **L** (D55) | `flows/escrow/refund` | IMPLEMENTED |
| `withdrawReturnedDelivery()` — destino sempre o vendedor (D105) | external | nonpayable | vendedor (D99) | `Refunded`, com devolução pendente | **L** (D99) | `flows/escrow/withdraw-returned-delivery` | IMPLEMENTED |
| `state()` · `escrowId()` · `parties()` · `termsCommitment()` · `payment()` · `delivery()` · `deadline()` · `feeBps()` · `dispute()` · `arbitrationEndsAt()` · `deliveryReturnPending()` · `heldNetAmount()` | external | view | qualquer | — | — | — | IMPLEMENTED |
| `settlementHold()` · `paymentFundedAt()` · `settlementReleaseAt()` (0 se o BRL não foi emitido) | external | view | qualquer (app: "pagamento liberado em…") | — | — | — | IMPLEMENTED |
| `VERSION() returns (uint16)` — constante da implementação (PROP-37) | external | view (constante pública) | qualquer (indexer, SOC, `createGroup`) | — | — | — | IMPLEMENTED |
| `FACTORY()` · `ACCESS_MANAGER()` · `BRL_TOKEN()` · `RECEIVABLE_NFT()` · `IDENTITY_REGISTRY()` · `TIMELOCK()` | external | view | qualquer | — | — | — | IMPLEMENTED |
| `isReceivableTransferLocked() returns (bool)` — `Disputed`, janela de 3 dias (D60) ou carência em curso (PROP-38) | external | view | `ReceivableNFT` (D60) | — | — | — | IMPLEMENTED |

**Entregue em duas partes:** a #8 (inicialização, fluxos de valor e views) e a #9 (disputa, reversão e reembolso).
Com a #9, o `Escrow` herda `IEscrow`, o que o compilador usa para conferir que toda a interface está implementada. A
struct de storage já tinha os campos de disputa desde a #8, então o layout do beacon não mudou entre as partes.
`settle` e `resolveDispute(DeliveryFulfilled)` compartilham o mesmo `_settle`; `refund`, `resolveDispute(Refund)` e
`reversePayment` compartilham o mesmo `_refund`.

## BrlToken (ERC-20 restrito, UUPS, D76, PROP-15)

| Assinatura | Vis. | Mut. | Chamador | Pausa | Fluxo | Status |
| --- | --- | --- | --- | --- | --- | --- |
| `constructor(address factory)` — `FACTORY` imutável (previsto no deploy) e `_disableInitializers()` (PROP-22, D162) | — | — | deploy da implementação | — | `flows/deploy/` | IMPLEMENTED |
| `initialize(address accessManager)` — nome e símbolo `BRL` (D80) | external | nonpayable | deploy | — | `flows/deploy/` | IMPLEMENTED |
| `mint(uint256 amount)` — emite para o próprio `msg.sender` | external | nonpayable | escrow registrado (`factory.isEscrow`) | — (a pausa é conferida no `fundPayment`) | `flows/brl-token/brl-token` | IMPLEMENTED |
| `burn(uint256 amount)` — queima do saldo do `msg.sender` | external | nonpayable | escrow registrado | — | `flows/brl-token/brl-token` | IMPLEMENTED |
| `transfer`, `transferFrom`, `approve` (sobrescritas, `pure`) | external | pure | — | — | sempre revertem: `TransferDisabled()` (`flows/brl-token/brl-token`) | IMPLEMENTED |
| `decimals()` — 6 (D83), `pure` | external | pure | qualquer | — | — | IMPLEMENTED |
| `balanceOf`, `totalSupply`, `allowance` (sempre 0), `name`, `symbol`, `FACTORY` | external | view | qualquer | — | — | IMPLEMENTED |

## ReceivableNFT (ERC-721, UUPS)

| Assinatura | Vis. | Mut. | Chamador | Pausa | Fluxo | Status |
| --- | --- | --- | --- | --- | --- | --- |
| `constructor(address factory, address identityRegistry)` — imutáveis (PROP-22) e `_disableInitializers()` | — | — | deploy da implementação | — | `flows/deploy/` | IMPLEMENTED |
| `initialize(address accessManager)` — nome e símbolo (OPEN-33) | external | nonpayable | deploy | — | `flows/deploy/` | IMPLEMENTED |
| `mint(address seller)` — `tokenId = uint256(escrowId)` do escrow chamador | external | nonpayable | escrow registrado | — | `flows/receivable-nft/receivable-nft` | IMPLEMENTED |
| `burn()` — queima o token do escrow chamador, com quem estiver | external | nonpayable | o próprio escrow do token | — | `flows/receivable-nft/receivable-nft` | IMPLEMENTED |
| `transferFrom`, `safeTransferFrom` (2 variantes) (herdadas; `_update` sobrescrito) | external | nonpayable | detentor ou aprovado | B | `flows/receivable-nft/receivable-nft` | IMPLEMENTED |
| `approve`, `setApprovalForAll` (herdadas) | external | nonpayable | detentor | L | — | IMPLEMENTED |
| `escrowOf(uint256 tokenId) returns (address)` | external | view | qualquer | — | — | IMPLEMENTED |

## IdentityRegistry (UUPS, PROP-08)

| Assinatura | Vis. | Mut. | Chamador | Pausa | Fluxo | Status |
| --- | --- | --- | --- | --- | --- | --- |
| `constructor(address factory)` — `FACTORY` imutável (previsto no deploy) e `_disableInitializers()` (D162) | — | — | deploy da implementação | — | `flows/deploy/` | IMPLEMENTED |
| `initialize(address accessManager)` (D162) | external | nonpayable | deploy | — | `flows/deploy/` | IMPLEMENTED |
| `setKyc(address account, uint64 expiry)` | external | nonpayable | `KYC_REGISTRAR` (`restricted`) | B | `flows/identity-registry/identity-registry` | IMPLEMENTED |
| `revokeKyc(address account)` | external | nonpayable | `KYC_REGISTRAR` | L | `flows/identity-registry/identity-registry` | IMPLEMENTED |
| `isVerified(address account) returns (bool)` · `validUntil(address account) returns (uint64)` · `FACTORY() returns (address)` | external | view | qualquer | — | — | IMPLEMENTED |

## AuditAnchor (UUPS, D73)

| Assinatura | Vis. | Mut. | Chamador | Pausa | Fluxo | Status |
| --- | --- | --- | --- | --- | --- | --- |
| `constructor()` — só `_disableInitializers()`: não lê a pausa, então não precisa da factory | — | — | deploy da implementação | — | `flows/deploy/` | IMPLEMENTED |
| `initialize(address accessManager)` — `InvalidAccount` se nulo | external | nonpayable | deploy | — | `flows/deploy/` | IMPLEMENTED |
| `anchor(bytes32 merkleRoot, uint64 fromSeq, uint64 toSeq)` | external | nonpayable | `AUDIT_ANCHOR` (`restricted`) | L | `flows/audit-anchor/anchor` | IMPLEMENTED |
| `lastToSeq() returns (uint64)` · `rootOf(uint64 toSeq) returns (bytes32)` | external | view | qualquer (`AuditVerifier`) | — | — | IMPLEMENTED |

## EscrowPaymaster (ERC-4337, verifying, imutável; D88, D110)

Os tipos (`PackedUserOperation`, `PostOpMode`) e o layout do `paymasterData` dependem da versão do `EntryPoint`, a
fixar na configuração.

| Assinatura | Vis. | Mut. | Chamador | Pausa | Fluxo | Status |
| --- | --- | --- | --- | --- | --- | --- |
| `validatePaymasterUserOp(PackedUserOperation calldata op, bytes32 opHash, uint256 maxCost) returns (bytes context, uint256 validationData)` | external | nonpayable | só o `EntryPoint` | aplicada no signer (ERC-7562) | `flows/paymaster/escrow-paymaster` | PROPOSED |
| `postOp(PostOpMode mode, bytes calldata context, uint256 actualGasCost, uint256 actualFeePerGas)` | external | nonpayable | só o `EntryPoint` | — | `flows/paymaster/escrow-paymaster` | PROPOSED |
| `getHash(PackedUserOperation calldata op, uint48 validUntil, uint48 validAfter) returns (bytes32)` | public | view | signer (o mesmo digest) | — | — | PROPOSED |
| `setSponsorSigner(address)` · `setMaxCostPerOp(uint256)` · `withdrawTo(address, uint256)` · `addStake`, `unlockStake`, `withdrawStake` | external | nonpayable | Timelock (`restricted`) | — | `flows/paymaster/escrow-paymaster` (spec) | PROPOSED |
| `deposit()` | external | payable | qualquer | — | — | PROPOSED |

## Funções herdadas que precisam de atenção

| Contrato | Função herdada | Risco | Tratamento |
| --- | --- | --- | --- |
| todos os UUPS | `upgradeToAndCall` | upgrade sem atraso | `_authorizeUpgrade` só para o Timelock |
| `Escrow` (implementação) | `initialize` chamado direto na implementação | takeover da implementação | `_disableInitializers()` no constructor |
| `BrlToken` | `transfer`, `transferFrom`, `approve`, `permit` (se existir) | circulação do BRL | sobrescritas para reverter; não herdar `ERC20Permit` |
| `ReceivableNFT` | `safeTransferFrom` com callback no destino | reentrância pelo `onERC721Received` | restrições no `_update` antes do callback; destino com KYC |
| `UpgradeableBeacon` (um por grupo) | `upgradeTo`, `transferOwnership` | trocar o código das negociações do grupo | criado pela factory com dono = Timelock (D20, D122, PROP-36) |
