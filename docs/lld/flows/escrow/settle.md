# Escrow.settle

- ID: SC-ESCROW-SETTLE
- Status: IMPLEMENTED (`src/Escrow.sol`, issue #8); revisão em `../../../security/reviews/2026-12-13-escrow-value-flows.md`
- Referências: D44, D53, D64, D69, D77, D90, D91, D92, D133; ADR 0008, ADR 0016; T14, T28, T40, T50; I-C2, I-C4,
  I-C5, I-C6, I-C16, I-C17, I-O14
- Diagrama: `settle.mmd`
- Responsabilidade: liquidar a negociação (DvP): entregar o ativo ao comprador, queimar o BRL e registrar quanto o
  banco deve pagar ao detentor do recebível.
- Assinatura: `function settle() external nonReentrant`
- Chamador: comprador, vendedor, detentor do NFT, ou o signer com `SETTLER` (atraso zero) (D53).
- Estados: `Ready` → `Settled` ou `PaymentHeld`. Pausa: **bloqueada** (D91).

## Fronteira de confiança

O contrato garante que o desfecho é único e que os valores se conservam. **O Pix ao detentor é off-chain**: o
banco reage ao evento `Settled` (ou `HeldPaymentReleased`) indexado, com o `eventId` como chave de idempotência
(D77, I-O14). Se o banco não pagar, o contrato não tem como saber (T40); o controle é o alerta de evento sem Pix.

## Pré-condições

| Nó | Condição | Erro |
| --- | --- | --- |
| C00 | sistema não pausado | `EnforcedPause()` |
| C01 | `state == Ready` (as duas contrapartidas cumpridas) | `InvalidState(state)` |
| C07 | **carência cumprida:** `block.timestamp >= paymentFundedAt + settlementHold` (D133) | `SettlementHoldActive(releaseAt)` |
| C02, C03 | chamador é comprador, vendedor, detentor, ou `SETTLER` com atraso zero | `Unauthorized(msg.sender)` |

Não há checagem de prazo: em `Ready`, o deadline deixou de importar (D51). A carência é outra coisa: ela conta a
partir da emissão do BRL (`paymentFundedAt`, gravado no `fundPayment`), com duração fotografada na criação, como a
taxa (D133). Ela corre em tempo real, **sem descontar pausa** (PROP-32): o MED segue o relógio do mundo, não o do
contrato. Durante a carência, a única saída de uma negociação `Ready` é a reversão (`reversePayment`, D135).

## Cálculo (unidade: BRL com 6 casas)

```text
fee = (amount * feeBps / 10_000) / 1e4 * 1e4     // arredondada para baixo ao centavo (D90)
net = amount - fee
```

Exemplo: R$ 5.000,00 = 5_000_000_000 unidades; `feeBps` = 100 → `fee` = 50_000_000 (R$ 50,00); `net` =
4_950_000_000 (R$ 4.950,00). O resto do arredondamento fica com o detentor, nunca com a plataforma. Conservação:
`net + fee == amount` (I-C2).

## Effects, interactions e eventos

| Caminho | Effects | Interactions | Evento |
| --- | --- | --- | --- |
| detentor com KYC | `state = Settled` | entrega ao comprador (se on-chain); `BRL.burn(amount)`; `NFT.burn()` | `Settled(escrowId, holder, net, fee)` |
| detentor sem KYC (D44) | `state = PaymentHeld`; `heldNetAmount = net` | entrega ao comprador (se on-chain); `BRL.burn(fee)`; NFT continua com o detentor | `PaymentHeld(escrowId, holder, net, fee)` |

O estado final é gravado **antes** de qualquer transferência (CEI). A entrega ao comprador acontece nos dois
caminhos: a retenção é só do pagamento ao detentor, não da troca.

## Pós-condições e invariantes

- `Settled`: saldo de BRL zero (I-C16), NFT queimado (I-C7), entrega com o comprador.
- `PaymentHeld`: saldo de BRL = `heldNetAmount`; o NFT continua existindo para identificar quem recebe.
- Nenhum caminho volta a `Ready`; não existe segundo `settle` (I-C4, I-C5).

## Cenários de ataque e falha

| Cenário | Resultado |
| --- | --- |
| `SETTLER` comprometido chama `settle` | só liquida o que já está `Ready`; não muda valores nem destinatários (T14) |
| Terceiro qualquer chama `settle` | `Unauthorized` |
| Detentor perdeu o KYC depois de comprar o recebível | `PaymentHeld`; a liberação vem com `releaseHeldPayment` |
| Token de entrega reentra no `safeTransfer` | `nonReentrant` e estado final já gravado |
| Plataforma fora do ar | comprador, vendedor ou detentor liquidam sozinhos, com gás do paymaster (D53, D88) |
| Liquidar logo depois do Pix, antes de um MED chegar | `SettlementHoldActive` até o fim da carência (I-C17) |
| Atalho pela disputa: abrir e decidir `DeliveryFulfilled` durante a carência | o `resolveDispute` aplica a mesma checagem (PROP-31) |

## Testes

Sucesso nos dois caminhos (com e sem KYC do detentor), com entrega ERC-20, ERC-721 e off-chain; cada chamador
permitido; `test_RevertWhen_SettleByStranger`; `test_RevertWhen_SettleNotReady`; fuzz de `amount` e `feeBps` com
`net + fee == amount`; caso `feeBps = 0`; invariantes I-C2, I-C5 e I-C16. Carência:
`test_RevertWhen_SettleDuringHold` (um segundo antes de `releaseAt`), `test_Settle_AtHoldEnd` (exatamente em
`releaseAt`), `test_Settle_HoldNotExtendedByPause`; invariante I-C17.

## Origem dos requisitos

| Nó | Regra | Origem | Status |
| --- | --- | --- | --- |
| C01 | só em `Ready`; sem prazo | D51 | APPROVED |
| C07 | carência on-chain fotografada na criação | D133 | APPROVED |
| C07 | carência sem desconto de pausa | D136 (PROP-32) | APPROVED |
| C02, C03 | quem pode chamar | D53 | APPROVED |
| S02 | taxa fotografada, teto 100 bps, arredondada ao centavo | D64, D69, D90 | APPROVED |
| C04, E02 | retenção se o detentor não tem KYC | D44 | APPROVED |
| I06, I08 | queima do BRL (taxa inclusive) | D77, D91 | APPROVED |
| I05 | ERC-721 sai por `transferFrom` | D92 | APPROVED |
| — | entrega ao comprador mesmo em `PaymentHeld` | D98 | APPROVED |
