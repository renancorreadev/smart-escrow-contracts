# OPEN-24: escolha da smart account

> Status: **PROPOSED** (análise para decisão). Pesquisa feita em 2026-12-12. Afirmações sobre versões e auditorias
> vêm das fontes listadas no fim e **precisam ser conferidas no código e nos relatórios** na etapa de configuração,
> antes de fixar qualquer versão.

## Requisitos (decisões já tomadas)

| Requisito | Origem |
| --- | --- |
| ERC-4337 com EntryPoint padrão, bundler e paymaster | D87, D88 |
| Assinatura por passkey (WebAuthn, curva P-256) | D84 |
| Assinatura verificável por ERC-1271 (aceite do vendedor no `createEscrow`) | D74, D90 |
| Recuperação pela plataforma após KYC, com atraso que o dono pode cancelar | D89 (48 h) |
| Nada de conta escrita do zero: terceiro auditado | OPEN-24 |

## Candidatas

| | **Safe + módulo 4337 + passkey + recuperação** | **Coinbase Smart Wallet** | **OpenZeppelin `Account` (5.4+) + ERC-7579** | **Kernel (ZeroDev), ERC-7579** |
| --- | --- | --- | --- | --- |
| Passkey P-256 | `SafeWebAuthnSigner` (ERC-1271), usa o precompile quando a rede tem, ou um verificador em Solidity | nativo, com verificador P-256 próprio quando não há precompile | `SignerWebAuthn` com fallback P-256 | validador de passkey |
| ERC-1271 | sim | sim | sim | sim |
| Recuperação com atraso cancelável | módulo de recuperação social (Candide v0.2.0, auditoria Certora) com `cancelRecovery`; ou Safe RecoveryHub com Zodiac Delay Modifier | modelo de vários donos (passkey reserva); sem guardião com atraso pronto | módulo de recuperação ERC-7579 (montagem nossa) | módulos de recuperação ERC-7579 |
| Auditorias citadas | Safe em todas as versões; módulo 4337 (Ackee 2023, Certora 2024); passkey (Certora) | OpenZeppelin e Certora | biblioteca auditada; a **montagem** seria nossa | fornecedor e módulos próprios |
| Encaixe no projeto | **o Safe já é a governança (D9)**: um modelo de segurança só | ótimo para varejo; recuperação da D89 exigiria peça extra | mesma biblioteca dos nossos contratos | outro fornecedor e outro ecossistema de módulos |
| Custo e complexidade | mais gás (proxy + módulo + signer) e mais peças | menor | médio | médio |

## Ponto de atenção na recuperação

O módulo de recuperação social auditado do ecossistema Safe oferece períodos de carência fixos de **3, 7 ou 14
dias** (um endereço de módulo por período). A D89 fala em **48 h**. Usar esse módulo exige ajustar a D89 para 3 dias,
ou usar o caminho do Safe RecoveryHub com Zodiac Delay Modifier, cujo atraso é configurável.

## Lição do incidente recente com carteiras ERC-4337

Num incidente de dezembro de 2026 com carteiras ERC-4337 na Arbitrum, a causa ainda não foi publicada. As análises
indicam que as operações passaram pela validação de assinatura, e que o EntryPoint funcionou como projetado. A
lição que vale para nós: **listar toda autoridade capaz de autorizar ações nas contas** e tratar cada uma como chave
crítica. No nosso desenho, isso inclui o **guardião de recuperação da plataforma** (D89), que hoje não está entre os
papéis do HSM.

## Versão do EntryPoint

As fontes citam o EntryPoint v0.7, o v0.8 (março de 2025, com suporte a EIP-7702) e um v0.9 marcado em novembro de
2026. A versão certa é a que **a conta escolhida e o bundler do laboratório suportam juntos**; isso se confere na
etapa de configuração.

## Fontes

- [Safe: passkeys](https://docs.safe.global/home/passkeys-safe)
- [Candide: recuperação com guardiões](https://docs.candide.dev/wallet/plugins/recovery-with-guardians/)
- [Safe{RecoveryHub}](https://help.safe.global/articles/9622260218-account-recovery-with-saferecoveryhub)
- [Safe Wallet Deep Dive 2026](https://eco.com/support/en/articles/15254042-safe-wallet-deep-dive-2026-multisig-and-smart-accounts)
- [Coinbase Smart Wallet Deep Dive 2026](https://eco.com/support/en/articles/15254041-coinbase-smart-wallet-deep-dive-2026)
- [OpenZeppelin: smart accounts](https://docs.openzeppelin.com/contracts/5.x/accounts) e
  [WebAuthn smart accounts](https://docs.openzeppelin.com/contracts/5.x/learn/webauthn-smart-accounts)
- [OpenZeppelin Community Contracts: módulos de conta](https://docs.openzeppelin.com/community-contracts/account-modules)
- [EntryPoint v0.8](https://erc4337.substack.com/p/entrypoint-v08-released)
- [Análise do incidente Dory (causa não confirmada)](https://shattered.io/dory-exploit-arbitrum-2-31-million-erc-4337-wallet-drain-dec-8/)
