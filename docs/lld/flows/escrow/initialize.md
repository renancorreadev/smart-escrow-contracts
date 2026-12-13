# Escrow.initialize

- ID: SC-ESCROW-INITIALIZE
- Status: IMPLEMENTED (`src/Escrow.sol`, issue #8); revisão em `../../../security/reviews/2026-12-13-escrow-value-flows.md`
- Referências: D7, D20, D25, D64, D72, D82, D92; ADR 0002; T25; I-C7
- Diagrama: `initialize.mmd`
- Responsabilidade: gravar a negociação no proxy recém-criado e emitir o recebível ao vendedor, na mesma tx do
  CREATE2 (sem janela para outra conta inicializar).
- Assinatura: `function initialize(Voucher calldata v, uint16 feeBpsSnapshot, uint32 settlementHoldSnapshot)
  external initializer`
- Chamador autorizado: só a factory (`FACTORY`, imutável na implementação, D92).
- Estados: nenhum → `Active`. Pausa: não se aplica (a pausa já foi conferida no `createEscrow`).

## Pré-condições

| Nó | Condição | Erro |
| --- | --- | --- |
| C00 | proxy ainda não inicializado; a implementação nunca é inicializável (`_disableInitializers` no constructor) | `InvalidInitialization()` |
| C01 | `msg.sender == FACTORY` | `NotFactory(msg.sender)` |
| C02 | (no NFT) o chamador é escrow registrado | `NotEscrow` propagado |

## Effects e interactions

| Nó | Ação |
| --- | --- |
| E01–E05 | grava os dados do voucher, a taxa e a carência fotografadas (D64, D133), as duas contrapartidas (pagamento sempre em BRL, D82) e o estado `Active` |
| I01–I03 | `ReceivableNFT.mint(seller)`: o NFT confere `factory.isEscrow(msg.sender)`, lê o `escrowId()` do escrow chamador e emite `tokenId = uint256(escrowId)` para o vendedor |

O mint do NFT é a única chamada externa. Ele acontece depois de todo o estado gravado (CEI), e o NFT só lê o
`escrowId()` do escrow, sem chamar nada que mude estado.

## Pós-condições e invariantes

- Estado `Active`, nenhuma contrapartida cumprida, saldo de BRL zero.
- Exatamente um NFT para a negociação, com o vendedor (I-C7). Como o KYC do vendedor foi conferido no
  `createEscrow`, a regra de KYC do recebível vale desde o mint.

## Cenários de ataque e falha

| Cenário | Resultado |
| --- | --- |
| Alguém chama `initialize` direto na implementação | `InvalidInitialization` (T25) |
| Alguém chama `initialize` num proxy já criado | `InvalidInitialization` (o proxy foi inicializado na mesma tx do CREATE2) |
| Chamador não é a factory | `NotFactory` |
| `tokenId` já existe no NFT | revert herdado: impossível na prática, porque cada `escrowId` é criado uma vez (I-C9) |

## Testes

`test_Initialize_SetsVoucherFields`, `test_Initialize_MintsReceivableToSeller`,
`test_RevertWhen_InitializeOnImplementation`, `test_RevertWhen_InitializeTwice`,
`test_RevertWhen_InitializeNotFromFactory`.

## Origem dos requisitos

| Nó | Regra | Origem | Status |
| --- | --- | --- | --- |
| C00 | `_disableInitializers` e inicialização única | ADR 0002 | APPROVED |
| C01 | só a factory, endereço imutável | D92 (PROP-22) | APPROVED |
| E02 | taxa fotografada | D64 | APPROVED |
| E02 | carência fotografada | D133 | APPROVED |
| E03 | pagamento sempre em BRL | D82 (PROP-16) | APPROVED |
| I01 | NFT do recebível ao vendedor na criação | D7 | APPROVED |
| I03 | `tokenId = uint256(escrowId)` | D72 (PROP-07) | APPROVED |
