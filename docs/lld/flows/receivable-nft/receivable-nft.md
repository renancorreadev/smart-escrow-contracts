# ReceivableNFT: mint, burn e todas as rotas de transferência

- IDs: SC-RECEIVABLENFT-MINT, SC-RECEIVABLENFT-BURN, SC-RECEIVABLENFT-TRANSFER
- Status: IMPLEMENTED (`src/ReceivableNFT.sol`, issue #6); revisão em
  `../../../security/reviews/2026-12-12-receivable-nft.md`
- Referências: D7, D26, D44, D60, D68, D72, D91, D92, D133, D136; T29, T50; I-C7, I-C8
- Implantação: `constructor(address factory, address identityRegistry)` com imutáveis (PROP-22) e
  `initialize(address accessManager)`, como no deploy n4/n5; nome e símbolo pela OPEN-33
- Diagrama: `receivable-nft.mmd`
- Responsabilidade: representar o direito, condicionado à entrega, de receber o pagamento da negociação (D60), e só
  deixá-lo circular entre endereços com KYC, fora das janelas de trava.

## Rotas e regras

| Rota | Quem chama | Regras |
| --- | --- | --- |
| `mint(address seller)` | o escrow, no `initialize` | escrow registrado; `tokenId = uint256(escrowId)`; destino com KYC; `_mint` sem callback (um `_safeMint` deixaria a conta do vendedor reentrar na criação da negociação) |
| `burn()` | o próprio escrow do token | escrow registrado (conferido antes, para uma conta sem código receber `NotEscrow` e não um erro de decodificação) e `escrowOf[tokenId] == msg.sender`; queima com quem estiver, sem trava, pausa ou KYC; apaga `escrowOf` |
| `transferFrom`, `safeTransferFrom` (2 variantes) | dono ou aprovado | sistema não pausado; recebível não travado; destino com KYC; autorização do ERC-721 |
| `approve`, `setApprovalForAll` | dono | sem restrição: aprovar não move nada, e toda transferência passa pelas regras acima |

## Por que tudo passa por `_update`

No ERC-721 do OpenZeppelin 5.x, mint, burn e as três rotas de transferência terminam em
`_update(to, tokenId, auth)`. As regras ficam ali, **antes** do `super._update` e antes do callback
`onERC721Received` do `safeTransferFrom`: não existe rota que as contorne. Assinatura conferida no OpenZeppelin
5.7.0: `_update(address to, uint256 tokenId, address auth) internal virtual returns (address)`.

Ordem implementada: pausa e trava (só em cessão), KYC do destino (mint e cessão) e, por último, a autorização do
ERC-721 dentro do `super._update`. Por isso, uma conta sem autorização recebe primeiro o erro de pausa, trava ou KYC.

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

| Outro escrow registrado informa o mesmo `escrowId` (impossível pela factory) | não queima (`NotEscrow`) nem emite de novo (`ERC721InvalidSender`) |

## Testes

| Camada | Arquivo | O que cobre |
| --- | --- | --- |
| BTT | `test/integration/concrete/receivable-nft/{mint,burn,transfer}/` | cada ramo; os testes de cessão rodam nas três rotas |
| Unit e fuzz | `test/unit/receivable-nft/ReceivableNFT.t.sol` | deploy, metadados, upgrade, namespace ERC-7201, aprovações liberadas na pausa e na trava, KYC revogado do detentor, reentrância pelo `onERC721Received`, escrow clonado, `FACTORY` sem código; fuzz de `tokenId = escrowId`, das regras de cessão (pausa × trava × KYC × rota) e de chamador não registrado |
| Invariantes | `test/invariant/receivable-nft/ReceivableNFT.invariant.t.sol` | I-C7 e I-C8: nenhuma cessão fura pausa, trava ou KYC, e nenhuma que cumpre as regras é recusada; cada recebível vivo continua ligado ao seu escrow; a soma dos saldos é o número de recebíveis vivos |

A janela de 3 dias e a carência são calculadas pelo `Escrow` (`isReceivableTransferLocked`); o fuzz ao redor de
`deadline - 3 days` e de `paymentFundedAt + settlementHold` (`testFuzz_ReceivableLockWindow`) fica com o Escrow (#8).
Aqui a trava vem do `MockEscrow`.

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
