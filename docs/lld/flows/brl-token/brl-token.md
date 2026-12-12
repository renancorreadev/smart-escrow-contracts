# BrlToken: mint, burn e trava de circulação

- IDs: SC-BRLTOKEN-MINT, SC-BRLTOKEN-BURN, SC-BRLTOKEN-TRANSFER
- Status: PROPOSED
- Referências: D75, D76, D80, D82, D83; T39; I-C14, I-C15, I-C16, I-O13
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
vez, inclusive as que uma versão futura da biblioteca venha a acrescentar. A assinatura exata do `_update` precisa ser
conferida na versão fixada (OPEN-01).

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

## Testes

Mint e burn por escrow registrado; `NotEscrow` para conta comum; `TransferDisabled` em `transfer`, `transferFrom` e
`approve`; invariante: soma dos saldos dos escrows = `totalSupply` (I-C14).

## Origem dos requisitos

| Regra | Origem | Status |
| --- | --- | --- |
| token restrito, sem circulação | D76 | APPROVED |
| emissão e queima só por escrow | D82 (PROP-14, PROP-15) | APPROVED |
| 6 casas, nome e símbolo BRL | D80, D83 | APPROVED |
| `amount > 0` no mint | D104 | APPROVED |
