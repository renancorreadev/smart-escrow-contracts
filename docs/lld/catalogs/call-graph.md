# Grafo de chamadas

> Status: **PROPOSED**. Chamadas próprias, herdadas e externas de cada função que muda estado, com o risco de
> callback. CEI (checks, effects, interactions) em todas: o estado muda **antes** de qualquer chamada que transfira
> valor.

## Por função

| Função | Leituras externas (view) | Chamadas que mudam estado | Callback possível | Proteção |
| --- | --- | --- | --- | --- |
| `EscrowFactory.createEscrow` | `AccessManager.hasRole` (aprovador, árbitro); `IdentityRegistry.isVerified` (partes); `IERC1271.isValidSignature` no vendedor (smart account) | `Create2` do `BeaconProxy`; `Escrow.initialize`; dentro dele, `ReceivableNFT.mint` | **sim**: `isValidSignature` executa código da conta do vendedor | marcar o voucher como `Used` **antes** de criar; `isValidSignature` é `view` (`staticcall`) |
| `Escrow.fundPayment` | `factory.paused()`; `AccessManager.hasRole` | `BrlToken.mint` | não (BRL é nosso, sem hooks) | estado antes do mint; `nonReentrant` |
| `Escrow.depositDelivery` | `factory.paused()` | ERC-20: `safeTransferFrom` + checagem de saldo; ERC-721: `transferFrom` + `ownerOf` (PROP-20) | ERC-20 da allowlist: não esperado; ERC-721 com `safeTransferFrom`: **sim**, por isso a PROP-20 | `nonReentrant`; estado antes da transferência; allowlist (D47) |
| `Escrow.attest` | `factory.paused()`; `AccessManager.hasRole` | nenhuma | não | — |
| `Escrow.settle` | `factory.paused()`; `AccessManager.hasRole` (se `SETTLER`); `ReceivableNFT.ownerOf`; `IdentityRegistry.isVerified` | `BrlToken.burn`; entrega ao comprador (ERC-20 `safeTransfer` ou ERC-721 `transferFrom`); `ReceivableNFT.burn` | ERC-721 com `safeTransferFrom` para smart account: **sim** | `nonReentrant`; estado final gravado antes; usar `transferFrom` na saída (proposta) |
| `Escrow.releaseHeldPayment` | `factory.paused()`; `ownerOf`; `isVerified` | `BrlToken.burn`; `ReceivableNFT.burn` | não | `nonReentrant`; estado antes |
| `Escrow.openDispute` | `factory.paused()` | `ReceivableNFT` não muda: a trava é lida de `isReceivableTransferLocked()` | não | — |
| `Escrow.resolveDispute` | `factory.paused()`; `AccessManager.hasRole` (árbitro) | o mesmo que `settle` ou `refund` | como `settle` | `nonReentrant`; estado antes |
| `Escrow.refund` | — (não consulta a pausa, D55) | `BrlToken.burn`; devolução da entrega ao vendedor; `ReceivableNFT.burn` | como `settle` | `nonReentrant`; estado antes |
| `ReceivableNFT` transferência | `factory.paused()`; `Escrow.isReceivableTransferLocked()`; `IdentityRegistry.isVerified(to)` | — | `safeTransferFrom` chama `onERC721Received` no destino | checagens no `_update`, antes do callback |
| `BrlToken.mint`, `burn` | `factory.isEscrow(msg.sender)` | — | não | — |

## Ciclos de dependência

- `ReceivableNFT` lê `Escrow.isReceivableTransferLocked()`, e o `Escrow` chama `ReceivableNFT.mint` e `burn`. Não é
  reentrância de valor: a leitura é `view`, e mint e burn não chamam o escrow de volta.
- **Deploy:** a implementação do `Escrow` precisa do endereço da factory (imutável, PROP-22); a factory precisa do
  Beacon; o Beacon precisa da implementação. O ciclo se resolve no fluxo de deploy (OPEN-25).

```mermaid
flowchart LR
    FAC["EscrowFactory"] -->|"CREATE2 + initialize"| ESC["Escrow"]
    ESC -->|"mint, burn"| NFT["ReceivableNFT"]
    ESC -->|"mint, burn"| BRL["BrlToken"]
    ESC -->|"safeTransfer, transferFrom"| TOK["ERC-20 / ERC-721 da entrega"]
    ESC -.->|"paused, isEscrow"| FAC
    ESC -.->|"hasRole"| AM["AccessManager"]
    ESC -.->|"isVerified"| IR["IdentityRegistry"]
    NFT -.->|"isReceivableTransferLocked"| ESC
    NFT -.->|"isVerified"| IR
    NFT -.->|"isEscrow, paused"| FAC
    BRL -.->|"isEscrow"| FAC
    FAC -.->|"isValidSignature (ERC-1271)"| ACC["Smart account do vendedor"]
    FAC -.->|"hasRole"| AM
    FAC -.->|"isVerified"| IR
```
