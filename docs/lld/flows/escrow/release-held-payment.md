# Escrow.releaseHeldPayment

- ID: SC-ESCROW-RELEASEHELDPAYMENT
- Status: IMPLEMENTED (`src/Escrow.sol`, issue #8); revisão em `../../../security/reviews/2026-12-13-escrow-value-flows.md`
- Referências: D26, D44, D73, D77, D91; ADR 0008; T29, T40; I-C7, I-C16, I-O14
- Diagrama: `release-held-payment.mmd`
- Responsabilidade: liberar o pagamento retido quando o detentor do recebível volta a ter KYC válido.
- Assinatura: `function releaseHeldPayment() external nonReentrant`
- Chamador: qualquer conta (D73): a regra está no contrato, não em quem chama.
- Estados: `PaymentHeld` → `Settled`. Pausa: **bloqueada** (D91).

## Pré-condições

| Nó | Condição | Erro |
| --- | --- | --- |
| C00 | sistema não pausado | `EnforcedPause()` |
| C01 | `state == PaymentHeld` | `InvalidState` |
| C02 | detentor atual do NFT com KYC válido | `HolderNotVerified(holder)` |

O detentor é lido **na hora** (`ownerOf`). Enquanto está em `PaymentHeld`, o NFT pode ser transferido a outro
endereço com KYC (D26); nesse caso, quem recebe é o novo detentor, que já passou pela checagem de KYC na
transferência.

## Effects, interactions e eventos

Zera `heldNetAmount`, passa a `Settled`, queima o BRL retido e o NFT, e emite
`HeldPaymentReleased(escrowId, holder, net)`. O banco faz o Pix de `net` ao detentor ao ver o evento (D77,
I-O14). A taxa já foi queimada no `settle` (D91).

## Cenários

| Cenário | Resultado |
| --- | --- |
| Detentor ainda sem KYC | `HolderNotVerified` |
| Liberação repetida | `InvalidState` (já está `Settled`) |
| Detentor transferiu o NFT a alguém com KYC | o novo detentor recebe; nada mais precisa ser feito |

## Questão de negócio ainda aberta

Prazo e rito de regularização do KYC (P14, compliance): o contrato não tem prazo para `PaymentHeld`, e o
pagamento pode ficar retido indefinidamente se o KYC nunca for regularizado.

## Testes

Liberação após `setKyc` do detentor; revert sem KYC; `test_ReleaseHeldPayment_ByAnyone`; liberação a um novo
detentor depois de transferência; bloqueio na pausa; invariante I-C16.

## Origem dos requisitos

| Nó | Regra | Origem | Status |
| --- | --- | --- | --- |
| — | qualquer conta chama | D73 (PROP-11) | APPROVED |
| C02 | KYC do detentor atual | D44, D72 (PROP-10) | APPROVED |
| I03 | queima do líquido retido | D77 | APPROVED |
| C00 | bloqueada na pausa | D91 | APPROVED |
