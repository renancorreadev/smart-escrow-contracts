# Inventário de contratos

> Status: **DRAFT**. Base: decisões D1–D61 e ADRs 0001–0008 ([decisões](https://github.com/renancorreadev/smart-escrow/blob/main/docs/architecture/README.md), [ADRs](https://github.com/renancorreadev/smart-escrow/tree/main/docs/architecture/adr) no smart-escrow). O que este LLD propõe e
> ainda não foi aprovado está marcado **PROPOSED**; lacunas, **OPEN**; contradições, **CONFLICT** (detalhes em
> `decisions-open.md`). Versão do OpenZeppelin ainda não fixada no projeto (**OPEN-01**): toda API citada aqui
> precisa ser conferida na versão escolhida.

## Contratos próprios

| Contrato | Finalidade | Responsabilidade exclusiva | Dados sob sua autoridade | Ativos sob seu controle | Implantação | Impacto de comprometimento |
| --- | --- | --- | --- | --- | --- | --- |
| `EscrowFactory` | Criar negociações a partir de voucher | validar o voucher EIP-712 e o aceite do vendedor (D74, ERC-1271), criar o `BeaconProxy` por CREATE2 e inicializá-lo na mesma tx, registrar escrows válidos | escrows registrados, vouchers usados ou revogados (D66), allowlist de ativos de entrega (D47, D63), taxa vigente com teto de 100 bps (D69), **pausa global (D68)** | nenhum | UUPS (D21) | cria negociações sem aprovação; muda taxa e allowlist; com pausa global, para o sistema |
| `Escrow` | Uma negociação | custódia das contrapartidas on-chain (BRL do pagamento; ERC-20 ou ERC-721 da entrega), emissão do BRL via `fundPayment` (PROP-14), atestação, liquidação DvP com queima do BRL, disputa, reembolso, retenção por KYC | partes, árbitro, contrapartidas, deadline, estado, dados da disputa | as contrapartidas on-chain depositadas | implementação atrás de `UpgradeableBeacon`; uma instância `BeaconProxy` por negociação (D20, D25) | perda dos fundos de **todas** as negociações, via upgrade do Beacon |
| `BrlToken` | Token de recibo **BRL** (D75, D76, D80) | representar 1:1 os reais congelados na conta bolsão para cada negociação; emissão só por escrow registrado, queima só pelo escrow sobre o próprio saldo; sem `transfer`, `transferFrom` nem `approve` (PROP-15) | saldo de BRL por escrow e `totalSupply` | nenhum ativo real: o lastro é o saldo congelado no banco, **fora da chain** | UUPS (PROP-15) | emissão sem lastro ("pagar" sem Pix); mitigado por D78 no contrato e pela conciliação off-chain (OPEN-17) |
| `ReceivableNFT` | Recebível do vendedor | mint, lock e burn por escrows registrados; restrição de transferência (KYC e janela de 3 dias, D26, D60) | titularidade dos recebíveis | nenhum (o NFT é o direito; o valor fica no Escrow) | UUPS (D21) | desvia o beneficiário do pagamento |
| `IdentityRegistry` | KYC on-chain | status de KYC por endereço, sem dado pessoal (D26, D43) | status e validade do KYC por endereço | nenhum | UUPS | dá KYC a quem não tem: recebe NFT e pagamento |
| `AuditAnchor` | Âncora da auditoria | guardar raízes Merkle em sequência (D28) | raízes, faixas de `seq`, bloco | nenhum | UUPS (D73) | ancora raiz falsa; a verificação off-chain detecta a divergência |

| `DeploymentBootstrap` | Configuração inicial dos papéis (D96) | no constructor, numa única tx: registrar as funções no `AccessManager`, conceder os papéis, dar `ADMIN_ROLE` ao Timelock e renunciar | nenhum depois do constructor | nenhum | criado uma vez (n14); sem funções públicas | nenhum depois do deploy: o contrato não tem papel nem função que mude estado |
| `EscrowPaymaster` | Patrocínio de gás (D88, D110) | aceitar só `UserOperation` com assinatura de patrocínio válida do `PAYMASTER_SIGNER`, dentro da validade e do teto de custo | endereço do signer de patrocínio, teto por operação, gasto por conta | depósito de ETH no `EntryPoint` (gás da plataforma) | **imutável** (PROP-30), com troca do signer via Timelock | drena o depósito de gás (T41); não acessa fundos das negociações |

## Contratos de terceiros (sem modificação)

| Contrato | Origem | Papel no sistema | Dono / admin |
| --- | --- | --- | --- |
| `UpgradeableBeacon` | OpenZeppelin | aponta todas as instâncias de `Escrow` para a implementação atual | `TimelockController` (D20) |
| `BeaconProxy` | OpenZeppelin | uma instância por negociação, criada pela factory por CREATE2 | — (sem admin próprio) |
| `ERC1967Proxy` | OpenZeppelin | proxy UUPS de `EscrowFactory`, `ReceivableNFT` e `IdentityRegistry` | autorização de upgrade no próprio contrato (`_authorizeUpgrade`) |
| `AccessManager` | OpenZeppelin | papéis: `BRL_MINTER`, `ATTESTOR`, `SETTLER`, `KYC_REGISTRAR`, `AUDIT_ANCHOR`, `ARBITER`, `TERMS_APPROVER`, `PAUSER` (D22, D39, D56, D80) | `TimelockController` (admin), Safe (pausa e revogação sem atraso, D41) |
| `TimelockController` | OpenZeppelin | atraso de 48 h para upgrade, taxa, allowlist e concessão de papel (D8) | proposer: Safe |
| `Safe` | Safe | multisig 2 de 3, proposer do timelock (D9); a tesouraria on-chain deixa de ser necessária com o BRL (PROP-19) | signatários |
| `EntryPoint` | ERC-4337 (implantação padrão) | recebe as `UserOperation` das smart accounts e cobra o gás do paymaster (D87) | — |
| Smart account das partes | Safe + módulo ERC-4337 + signer de passkey (WebAuthn) + módulo de recuperação social (D107) | carteira de cada parte: assina com passkey P-256, responde ERC-1271, recuperação com atraso de 3 dias cancelável pelo dono (D108) | a própria parte; a plataforma só como guardião de recuperação (`RECOVERY_GUARDIAN` no HSM, D109) |

## Interfaces e bibliotecas

| Elemento | Tipo | Uso |
| --- | --- | --- |
| `IEscrow`, `IEscrowFactory`, `IReceivableNFT`, `IIdentityRegistry`, `IAuditAnchor` | interfaces próprias | chamadas entre contratos e ABI para o backend (Web3j) |
| `SafeERC20` | biblioteca OpenZeppelin | depósito e saída de ERC-20 (tokens sem retorno) |
| `EIP712`, `ECDSA` (ou `SignatureChecker`) | OpenZeppelin | domínio e verificação do voucher |
| `Create2` | OpenZeppelin | cálculo do endereço previsto (o mesmo cálculo do signer e do indexer) |
| `ReentrancyGuard` (variante para proxy) | OpenZeppelin | `deposit`, `settle`, `refund`, `resolveDispute`, `releaseHeldPayment` |

Nenhuma biblioteca própria é proposta nesta etapa: cálculo de taxa e guardas cabem no `Escrow`.

## Fora da chain (fronteira de confiança)

| Responsabilidade | Quem garante | O contrato consegue verificar? |
| --- | --- | --- |
| Termos aprovados e KYC das partes antes da criação | escrow-api + signer (`TERMS_APPROVER`) | só a assinatura do voucher e o KYC on-chain |
| Evidência de entrega verdadeira | operadores + maker-checker + signer (D36, D40) | **não**: só o formato do compromisso e o `declaredAmount` (D50) |
| Pagamento fiat pela conta bolsão | banco + conciliação | **não**: não há atomicidade entre o Pix e a EVM |
| Lastro do BRL: `totalSupply` = reais congelados | banco + conciliação (OPEN-17) | **não**: o contrato só garante que a emissão é exata e única por negociação (D78) |
| Pix ao detentor depois de `Settled`, ou ao comprador depois de `Refunded` | banco, reagindo ao evento indexado | **não**: o contrato registra o desfecho; o pagamento em reais é off-chain (D77) |
| Status de KYC correto | sistema de KYC do banco + `KYC_REGISTRAR` | só o que foi registrado no `IdentityRegistry` |
| Mérito da decisão do árbitro | árbitro | só quem decide e se está no prazo |
