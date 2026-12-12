# ReceivableNFT: mint, burn e todas as rotas de transferência

- IDs: SC-RECEIVABLENFT-MINT, SC-RECEIVABLENFT-BURN, SC-RECEIVABLENFT-TRANSFER
- Status: PROPOSED
- Referências: D7, D26, D44, D60, D68, D72, D91, D92, D133, D136; T29, T50; I-C7, I-C8
- Diagrama: `receivable-nft.mmd`
- Responsabilidade: representar o direito, condicionado à entrega, de receber o pagamento da negociação (D60), e só
  deixá-lo circular entre endereços com KYC, fora das janelas de trava.

## Rotas e regras

| Rota | Quem chama | Regras |
| --- | --- | --- |
| `mint(address seller)` | o escrow, no `initialize` | escrow registrado; `tokenId = uint256(escrowId)`; destino com KYC |
| `burn()` | o próprio escrow do token | `escrowOf[tokenId] == msg.sender` |
| `transferFrom`, `safeTransferFrom` (2 variantes) | dono ou aprovado | sistema não pausado; recebível não travado; destino com KYC; autorização do ERC-721 |
| `approve`, `setApprovalForAll` | dono | sem restrição: aprovar não move nada, e toda transferência passa pelas regras acima |

## Por que tudo passa por `_update`

No ERC-721 do OpenZeppelin 5.x, mint, burn e as três rotas de transferência terminam em
`_update(to, tokenId, auth)`. As regras ficam ali, **antes** do `super._update` e antes do callback
`onERC721Received` do `safeTransferFrom`: não existe rota que as contorne. Assinatura a conferir na versão fixada
(OPEN-01).

## Quando o recebível trava (`Escrow.isReceivableTransferLocked()`)

| Estado da negociação | Trava? | Origem |
| --- | --- | --- |
| `Active`, antes de `deadline - 3 days` e fora da carência | não | D60 |
| `Active`, a partir de `deadline - 3 days` | **sim** | D60 |
| `Active` ou `Ready`, com BRL emitido e `block.timestamp < paymentFundedAt + settlementHold` (carência) | **sim** | D136 (PROP-38) |
| `Ready`, depois da carência | não | — |
| `Disputed` | **sim** | D14, D60 |
| `PaymentHeld` | não (o destino precisa ter KYC) | D44, D26 |
| `Settled`, `Refunded` | o token não existe mais (queimado) | I-C7 |

## Cenários

| Cenário | Resultado |
| --- | --- |
| Ceder o recebível a endereço sem KYC | `RecipientNotVerified` (I-C8) |
| Ceder na véspera do prazo, durante a disputa ou durante a carência | `ReceivableLocked` |
| Ceder com o sistema pausado | `EnforcedPause` |
| Smart account do destino reentra pelo `onERC721Received` | o estado do NFT já foi gravado; para mover de novo, ela passa pelas mesmas regras |
| Conta comum tenta mint ou burn | `NotEscrow` |

## Testes

Cada rota de transferência (as três) com e sem KYC, dentro e fora da trava, com e sem pausa; mint e burn só pelo
escrow; fuzz de transferências ao redor de `deadline - 3 days` e de `paymentFundedAt + settlementHold`
(`test_Receivable_LockedDuringHold`; I-C7, I-C8).

## Origem dos requisitos

| Regra | Origem | Status |
| --- | --- | --- |
| NFT do recebível ao vendedor | D7 | APPROVED |
| transferência só para KYC | D26 | APPROVED |
| trava de 3 dias e na disputa | D60 | APPROVED |
| trava durante a carência | D136 (PROP-38) | APPROVED |
| bloqueada na pausa | D68, D91 | APPROVED |
| `tokenId = uint256(escrowId)` | D72 | APPROVED |
| KYC do destino também no mint | D104 | APPROVED |
| `approve` e `setApprovalForAll` sem restrição | D104 | APPROVED |
