# Catálogo de constantes e configuração

> Status: **PROPOSED**, exceto onde indicado. Valor aprovado vem de uma decisão; sem decisão, o valor é `OPEN`.

| Nome | Contrato | Tipo | Unidade | Valor | Origem | Imutável ou governável |
| --- | --- | --- | --- | --- | --- | --- |
| `MAX_FEE_BPS` | EscrowFactory | `uint16` | bps | **100** | D69 (aprovado) | imutável (constante) |
| `AUDIT_MAX_BATCH_SIZE` | AuditAnchor | `uint64` | eventos | **1.000.000** | OPEN-32 (aprovado em 2026-12-12) | constante (muda só por upgrade) |
| `feeBps` inicial | EscrowFactory | `uint16` | bps | **100** | D65 (aprovado) | governável via timelock, até `MAX_FEE_BPS` |
| `BPS_DENOMINATOR` | Escrow | `uint256` | — | 10_000 | definição de bps | constante |
| `CENT` | Escrow, EscrowFactory | `uint256` | unidades de BRL | 1e4 (R$ 0,01 com 6 casas) | D83, D90 | constante |
| `ARBITRATION_PERIOD` | Escrow | `uint64` | segundos | **24 days** | D54 (aprovado) | constante (muda só por upgrade) |
| `RECEIVABLE_LOCK_WINDOW` | Escrow | `uint64` | segundos | **3 days** | D60 (aprovado) | constante |
| `settlementHold` inicial | EscrowFactory | `uint32` | segundos | **5 days** (laboratório; compliance confirma antes de produção) | D133 (aprovado) | governável via timelock, dentro dos limites; fotografado por negociação |
| `MIN_SETTLEMENT_HOLD`, `MAX_SETTLEMENT_HOLD` | EscrowFactory | `uint32` | segundos | **1 day**, **30 days** | PROP-32 | constantes |
| `VERSION` | Escrow (implementação) | `uint16` | — | 1 na primeira implementação; +1 a cada upgrade | PROP-37 | constante por implementação |
| `decimals()` | BrlToken | `uint8` | — | **6** | D83 (aprovado) | constante |
| `name()`, `symbol()` | BrlToken | `string` | — | **"BRL"** | D80 (aprovado) | inicialização |
| `name()`, `symbol()` | ReceivableNFT | `string` | — | "Smart Escrow Receivable", "SERCV" | OPEN-33 (proposto) | inicialização |
| Domínio EIP-712 | EscrowFactory | — | — | name `"SmartEscrowFactory"`, version `"1"` | proposta | inicialização |
| Atraso do timelock | TimelockController | `uint256` | segundos | **48 h** | D8, D41 (aprovado) | governável pelo próprio timelock |
| Quórum do Safe | Safe | — | — | **2 de 3** | D9 (aprovado) | governável pelo Safe |
| Atraso de recuperação da conta | módulo de recuperação do Safe | — | segundos | **3 dias** | D108 (aprovado) | escolhido pelo endereço do módulo |
| `maxCostPerOp` | EscrowPaymaster | `uint256` | wei | **OPEN** (calibrar com o gás real das operações) | proposta | governável via Timelock |
| Validade da assinatura de patrocínio | signer (`PAYMASTER_SIGNER`) | `uint48` | segundos | **5 min** | D119 (aprovado) | política do signer |

## Papéis no HSM que não são papéis do AccessManager

| Papel no HSM | Onde é reconhecido | Origem |
| --- | --- | --- |
| `PAYMASTER_SIGNER` | `EscrowPaymaster.sponsorSigner` | D110 |
| `RECOVERY_GUARDIAN` | guardião no módulo de recuperação de cada smart account | D109 |

## Papéis do AccessManager (ids `uint64`)

| Papel | Id proposto | Quem tem | Atraso de execução | Onde é conferido |
| --- | --- | --- | --- | --- |
| `ADMIN_ROLE` | 0 (padrão do OZ) | Timelock | — | administração do próprio `AccessManager` |
| `BRL_MINTER` | 1 | signer da plataforma | **zero** (exigido pelo `hasRole`, D62) | `Escrow.fundPayment` |
| `ATTESTOR` | 2 | signer da plataforma | zero | `Escrow.attest` |
| `SETTLER` | 3 | signer da plataforma | zero | `Escrow.settle` (alternativa às partes, D53) |
| `TERMS_APPROVER` | 4 | signer da plataforma | zero | `EscrowFactory.createEscrow` (signatário do voucher), `revokeVoucher` |
| `KYC_REGISTRAR` | 5 | signer da plataforma | zero | `IdentityRegistry.setKyc`, `revokeKyc` |
| `AUDIT_ANCHOR` | 6 | signer da plataforma | zero | `AuditAnchor.anchor` |
| `ARBITER` | 7 | carteiras dos árbitros aprovados | zero | `createEscrow` (D56), `resolveDispute` (D67) |
| `PAUSER` | 8 | Safe | zero (D41) | `EscrowFactory.pause` |
| `GUARDIAN` (cancelar operações agendadas) | 9 | Safe | zero | `AccessManager.cancel` |
| `ROLE_ADMIN_SAFE` | 10 | Safe | zero | admin dos papéis 1 a 7 e 11 (D101) |
| `PAYMENT_REVERSER` | 11 | signer da plataforma (chave própria no HSM; maker-checker e ordem do banco no signer) | zero | `Escrow.reversePayment` (D135) |

Os ids são arbitrários; o que importa é que backend, signer e scripts de deploy usem a mesma tabela.

**Atraso de concessão (`grantDelay`, D101):** 48 h nos papéis 1 a 7 e 11. Revogação sem atraso. Como a vigência
inicial depende do `minSetback` do `AccessManager`, a factory nasce pausada e só despausa depois da verificação
on-chain (D118).
