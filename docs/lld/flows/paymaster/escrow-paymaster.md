# EscrowPaymaster (verifying paymaster)

- IDs: SC-PAYMASTER-VALIDATE, SC-PAYMASTER-POSTOP, SC-PAYMASTER-ADMIN
- Status: PROPOSED
- Referências: D84, D87, D88, D107, D110; T41; ERC-4337, ERC-7562
- Diagrama: `escrow-paymaster.mmd`
- Responsabilidade: pagar o gás das smart accounts das partes, só para operações que o signer da plataforma
  aprovou.
- Implantação: **imutável** (PROP-30). O depósito de gás fica no `EntryPoint` em nome do endereço do paymaster;
  trocar o contrato significa abrir um depósito novo.

## Divisão de responsabilidades

| Quem | Confere |
| --- | --- |
| **Signer** (`PAYMASTER_SIGNER` no HSM), antes de assinar o patrocínio | a conta é de uma parte cadastrada; o destino é um contrato do Smart Escrow (factory, escrow registrado, NFT); o seletor está na lista; a operação foi simulada sem revert; o sistema **não** está pausado; limite de gasto por conta e por período; validade curta (`validUntil`) |
| **Paymaster on-chain** | só o `EntryPoint` chama; formato do `paymasterData`; teto de custo por operação; a assinatura de patrocínio é do signer configurado |
| **EntryPoint** | janela `validAfter`/`validUntil`; débito do depósito |

As regras de validação do ERC-4337 para bundlers (ERC-7562) restringem o storage que o paymaster pode ler durante
a validação: o próprio e o associado ao `sender`. Por isso a **pausa** e a **lista de escrows** ficam no signer, e
não no contrato.

## Funções

| Função | Quem chama | Regras |
| --- | --- | --- |
| `validatePaymasterUserOp(op, opHash, maxCost)` | `EntryPoint` | C01–C04 do diagrama. Assinatura inválida devolve `sigFailed` (não reverte), como manda o ERC-4337 |
| `postOp(mode, context, actualGasCost, actualFeePerGas)` | `EntryPoint` | acumula `spentBy[sender]` e emite `GasSponsored`; o limite por período é aplicado pelo signer com base nesse registro |
| `setSponsorSigner(address)` | Timelock (`restricted`, 48 h) | troca a chave de patrocínio |
| `setMaxCostPerOp(uint256)` | Timelock (`restricted`, 48 h) | teto de custo por operação |
| `deposit()` | qualquer conta (payable) | soma ao depósito no `EntryPoint` |
| `withdrawTo(address, uint256)` | Timelock (`restricted`, 48 h) | retira depósito |
| `addStake`, `unlockStake`, `withdrawStake` | Timelock (`restricted`) | stake exigido pelos bundlers para paymasters que usam storage próprio |

## Cenários

| Cenário | Resultado |
| --- | --- |
| Operação sem assinatura de patrocínio, ou assinada por outra chave | `sigFailed`: o bundler descarta, o paymaster não paga |
| Reuso da assinatura em outra operação | o hash cobre `sender`, `nonce` e `callData`: não confere |
| Assinatura em outra chain ou para outro paymaster | o hash cobre `chainid` e `address(this)` |
| Sistema pausado | o signer não assina; assinaturas emitidas antes expiram pela validade curta |
| Chave `PAYMASTER_SIGNER` vazada | o atacante patrocina operações até o teto por operação e enquanto a chave valer; o Safe pede ao Timelock a troca do signer, e o monitor de saldo alerta (T41) |
| Operação patrocinada que reverte na execução | o gás é pago mesmo assim: por isso a simulação no signer antes de assinar |

## Testes

Validação com assinatura válida, inválida, vencida e futura; reuso em outra operação; teto de custo; chamada fora
do `EntryPoint`; `postOp` acumulando gasto; testes com o `EntryPoint` real da versão fixada e um bundler local.

## Pendências

- Versão do `EntryPoint` (v0.7, v0.8 ou v0.9) compatível com o módulo ERC-4337 do Safe e com o bundler do
  laboratório: etapa de configuração. O formato do `PackedUserOperation` e do `paymasterData` depende dela.
- Bundler no laboratório: um container novo na stack do projeto.

## Origem dos requisitos

| Regra | Origem | Status |
| --- | --- | --- |
| paymaster da plataforma, só para os nossos contratos | D88 | APPROVED |
| modelo verifying com `PAYMASTER_SIGNER` | D110 | APPROVED |
| pausa e lista de escrows aplicadas no signer | restrição do ERC-7562 | PROPOSED |
| contrato imutável | proposta deste LLD (PROP-30) | PROPOSED |
| teto de custo por operação on-chain | proposta deste LLD | PROPOSED |
| administração pelo Timelock | proposta deste LLD | PROPOSED |
