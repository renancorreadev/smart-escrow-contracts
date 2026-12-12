# BrlToken: mint, burn e trava de circulação

- IDs: SC-BRLTOKEN-MINT, SC-BRLTOKEN-BURN, SC-BRLTOKEN-TRANSFER
- Status: IMPLEMENTED (`src/BrlToken.sol`, issue #5); revisão em `../../../security/reviews/2026-12-12-brl-token.md`
- Referências: D75, D76, D80, D82, D83; T39; I-C14, I-C15, I-C16, I-O13
- Implantação: `constructor(address factory)` com `FACTORY` imutável (PROP-22) e `initialize(address accessManager)`,
  como no IdentityRegistry (D162)
- Diagrama: `brl-token.mmd`
- Responsabilidade: representar 1:1, dentro de cada escrow, os reais congelados na conta bolsão, sem jamais
  circular.

## Assinaturas e regras

| Função | Quem chama | Regra |
| --- | --- | --- |
| `mint(uint256 amount)` | escrow registrado (`FACTORY.isEscrow`) | emite só para o próprio `msg.sender`; `amount > 0`. As regras de valor e unicidade (D78) estão no `Escrow.fundPayment` |
| `burn(uint256 amount)` | escrow registrado | queima só do próprio saldo |
| `transfer`, `transferFrom` | ninguém | sempre revertem com `TransferDisabled()` |
| `approve` | ninguém | sempre reverte com `TransferDisabled()`; não há `permit` (não herda `ERC20Permit`) |

## Por que tudo passa por `_update`

No ERC-20 do OpenZeppelin 5.x, mint, burn e transferência terminam no mesmo `_update(from, to, value)`.
Sobrescrevê-lo para aceitar **só** `from == 0` (mint) ou `to == 0` (burn) fecha todas as rotas de circulação de uma
vez, inclusive as que uma versão futura da biblioteca venha a acrescentar. Assinatura conferida no OpenZeppelin 5.7.0:
`_update(address from, address to, uint256 value) internal virtual`.

Além do `_update`, `transfer`, `transferFrom` e `approve` são sobrescritos para reverter direto com
`TransferDisabled()`. Sem isso, o `transferFrom` reverteria antes, com `ERC20InsufficientAllowance` (não há
allowance), e o `transfer` para o endereço zero com `ERC20InvalidReceiver`: o erro sairia diferente do catálogo. A
trava do `_update` continua como defesa em profundidade e é provada por um harness que chama o `_transfer` interno.

## Fronteira de confiança

O `BrlToken` não sabe nada sobre Pix nem sobre valores de negociação: ele confia no escrow registrado. A garantia de
lastro (`totalSupply` = reais congelados, I-O13) é da conciliação do banco, com a emissão conferida pelo signer (D86).

## Cenários

| Cenário | Resultado |
| --- | --- |
| Conta qualquer chama `mint` | `NotEscrow` |
| Escrow tenta queimar mais do que tem | `ERC20InsufficientBalance` |
| Alguém tenta transferir ou aprovar BRL | `TransferDisabled` (I-C14) |
| Escrow registrado, já encerrado, chama `mint` | impossível pelo código do `Escrow`: só o `fundPayment` emite, uma vez, em `Active` |
| Escrow queima zero (taxa arredondada a zero) | aceito: emite `Transfer(escrow, 0, 0)`; só o `mint` exige `amount > 0` (D104) |
| `FACTORY` previsto errado no deploy (sem código) | `mint` e `burn` revertem (falha fechada) |

## Testes

| Camada | Arquivo | O que cobre |
| --- | --- | --- |
| BTT | `test/integration/concrete/brl-token/{mint,burn,circulation}/` | cada ramo de `mint`, `burn` e da trava de circulação, incluindo o `_update` pelo harness |
| Unit e fuzz | `test/unit/brl-token/BrlToken.t.sol` | deploy, metadados, upgrade, isolamento entre escrows, `FACTORY` sem código, namespace ERC-7201 do ERC-20, fuzz de mint e burn, de chamador não registrado e de qualquer transferência |
| Invariantes | `test/invariant/brl-token/BrlToken.invariant.t.sol` | I-C14: `totalSupply` = soma dos saldos dos escrows = emitido − queimado; nenhuma conta de fora tem saldo ou allowance; rotas proibidas sempre revertem |

## Origem dos requisitos

| Regra | Origem | Status |
| --- | --- | --- |
| token restrito, sem circulação | D76 | APPROVED |
| emissão e queima só por escrow | D82 (PROP-14, PROP-15) | APPROVED |
| 6 casas, nome e símbolo BRL | D80, D83 | APPROVED |
| `amount > 0` no mint | D104 | APPROVED |
