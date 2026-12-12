# Matriz de controle de acesso

> Status: **PROPOSED**. Função × chamador × estado × pausa × atraso de governança. Ids de papéis em
> `constants.md`. Nos contratos de endereço fixo, os papéis usam `restricted` do `AccessManager`; nas instâncias de
> `Escrow`, `accessManager.hasRole(roleId, msg.sender)` com atraso de execução zero (D62).

## Funções de negócio

| Contrato.função | Quem pode chamar | Estados | Pausa (D91) | Atraso | Origem |
| --- | --- | --- | --- | --- | --- |
| `EscrowFactory.createEscrow` | `v.buyer` (smart account), com voucher do `TERMS_APPROVER` e aceite do vendedor | — | bloqueada | — | D24, D46, D74 |
| `EscrowFactory.revokeVoucher` | `TERMS_APPROVER` | voucher `Unused` | liberada | — | D66 |
| `Escrow.fundPayment` | `BRL_MINTER` | `Active` | bloqueada | — | D78, D81 |
| `Escrow.depositDelivery` | `seller` | `Active` | bloqueada | — | PROP-16 |
| `Escrow.attest` | `ATTESTOR` | `Active` | bloqueada | — | D40, D50 |
| `Escrow.settle` | `SETTLER`, `buyer`, `seller` ou detentor do NFT | `Ready`, após a carência | bloqueada | — | D53, D133 |
| `Escrow.reversePayment` | `PAYMENT_REVERSER` (signer exige ordem do banco + maker-checker) | `Active`, `Ready`, `Disputed`, com pagamento | bloqueada | — | D135 |
| `Escrow.releaseHeldPayment` | qualquer conta | `PaymentHeld` | bloqueada | — | D73 |
| `Escrow.openDispute` | `buyer` ou `seller` | `Active`, `Ready` | bloqueada | — | D14 |
| `Escrow.resolveDispute` | `arbiter` da negociação, com `ARBITER` | `Disputed`, antes de 24 dias | bloqueada | — | D54, D67 |
| `Escrow.refund` | qualquer conta | `Active` após o deadline; `Disputed` após 24 dias | **liberada** | — | D51, D54, D55 |
| `Escrow.withdrawReturnedDelivery` | `seller` | `Refunded`, com devolução pendente | **liberada** | — | D99 |
| `BrlToken.mint`, `burn` | escrow registrado, sobre o próprio saldo | — | (conferida no escrow) | — | D76, D82 |
| `ReceivableNFT.mint`, `burn` | escrow registrado, sobre o próprio token | — | — | — | D7 |
| `ReceivableNFT` transferências | detentor ou aprovado; destino com KYC; fora da trava | — | bloqueada | — | D26, D60 |
| `IdentityRegistry.setKyc` | `KYC_REGISTRAR` | — | bloqueada | — | PROP-08 |
| `IdentityRegistry.revokeKyc` | `KYC_REGISTRAR` | — | liberada | — | PROP-08 |
| `AuditAnchor.anchor` | `AUDIT_ANCHOR` | sequência contínua | liberada | — | D28, D73 |

## Funções de governança

| Contrato.função | Quem pode chamar | Pausa | Atraso | Origem |
| --- | --- | --- | --- | --- |
| `EscrowFactory.pause` | `PAUSER` (Safe) | — | **zero** | D41, D68 |
| `EscrowFactory.unpause` | Timelock | — | 48 h | D41 |
| `EscrowFactory.setFeeBps` (≤ 100 bps) | Timelock | liberada | 48 h | D17, D69 |
| `EscrowFactory.setDeliveryAssetAllowed` | Timelock | liberada | 48 h | D47 |
| `EscrowFactory.createGroup`, `setActiveGroup` | Timelock | liberada | 48 h | D122 |
| `EscrowFactory.setSettlementHold` (1 a 30 dias) | Timelock | liberada | 48 h | D133 |
| `Escrow.reassignArbiter` | Timelock | liberada | 48 h | D71 |
| `AccessManager.grantRole` (papéis operacionais) | Safe (`ROLE_ADMIN_SAFE`) | — | 48 h de `grantDelay`: o papel só vale depois | D41, D101 |
| `AccessManager.grantRole` (`ADMIN_ROLE`, `PAUSER`, `GUARDIAN`, `ROLE_ADMIN_SAFE`) | Timelock (admin) | — | 48 h do timelock | D41 |
| `AccessManager.revokeRole` (papéis operacionais) | Safe (`ROLE_ADMIN_SAFE`) | — | **zero** | D41, D101 |
| `AccessManager.cancel` (operação agendada) | `GUARDIAN` (Safe) | — | zero | D41 |
| `UpgradeableBeacon.upgradeTo` (um beacon por grupo) | Timelock (dono) | — | 48 h | D20, D122 |
| `upgradeToAndCall` (UUPS: factory, NFT, BRL, registry, anchor) | Timelock via `_authorizeUpgrade` | — | 48 h | D21, D73, D82 |

## Regras transversais

- O papel de emergência (`PAUSER`, revogação pelo Safe) **nunca** move fundos nem muda regras: só para e revoga.
- O `PAYMENT_REVERSER` é o único papel da plataforma que encerra uma negociação contra a vontade das partes. Por isso
  ele não age na pausa, não toca negociação liquidada e só devolve à conta de origem do Pix (D135).
- Nenhuma rota herdada contorna o timelock: `transferOwnership` do Beacon, `upgradeToAndCall` e a administração do
  `AccessManager` pertencem ao Timelock.
- Funções com papel no `Escrow` revertem se `hasRole` devolver atraso de execução diferente de zero
  (`RoleHasExecutionDelay`): papel com atraso não age direto numa negociação.
