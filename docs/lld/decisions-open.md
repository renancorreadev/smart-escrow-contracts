# Decisões em aberto do LLD

> Status: **DRAFT**. Nenhum fluxo de função será escrito sobre um item `CONFLICT` ou `OPEN` sem decisão.
> Itens `PROPOSED` viram regra quando o usuário aprovar.

## Pesquisa de versões para a OPEN-01, a OPEN-21 e a D118 (2026-12-12)

Fontes: releases do GitHub de cada projeto, `docs/bugs.json` do Solidity e o código do `AccessManager` na tag
v5.7.0. Nada foi compilado ainda (sandbox indisponível na sessão).

| Item | Achado | Consequência |
| --- | --- | --- |
| solc | última da série 0.8: **0.8.39** (19/11/2026); 0.9.0 saiu em 08/12/2026 (versão nova, com mudanças incompatíveis) | 0.8.39 corrige os bugs de severidade média recentes (`OverlappingRecursiveStorageStructCopyCorruption`, inclusive via IR). Continuam abertos `UnusedStoreEliminatorStaleOverlap` (baixa, otimizador Yul, corrigido só na 0.9.1) e `ABIDecodeStaticArrayMemoryAliasing` (muito baixa, só coder v1, que não usamos) |
| OpenZeppelin | estável: **v5.7.0** (29/07/2026); v5.8.0 ainda em release candidate | `AccessManager` com `pragma ^0.8.20` |
| `minSetback` | **5 dias** no `AccessManager` v5.7.0; `setGrantDelay` usa `withUpdate(newDelay, minSetback())` | confirma a janela que motivou a D118: o `grantDelay` de 48 h só vale 5 dias depois do deploy |
| EntryPoint | releases v0.7.0, v0.8.0 e v0.9.0 | o módulo ERC-4337 do Safe (`4337/v0.3.0`, último release) suporta **só o EntryPoint v0.7.0**. Com a D107 (Safe), o EntryPoint fica fixado na v0.7.0 |
| Módulos do Safe | `4337/v0.3.0`, `passkey/v0.2.1`, `recovery/v0.1.0` | versões a fixar; relatórios de auditoria a conferir na configuração |
| Rede Besu do laboratório | `genesis.json` só com `berlinBlock` e `londonBlock`: **EVM London** | sem `PUSH0` (Shanghai), sem `MCOPY` e transient storage (Cancun) e sem o precompile P-256 (Osaka, EIP-7951). Compilar para a EVM padrão do solc quebraria no Besu; a passkey cairia no verificador em Solidity (OPEN-21) |

## CONFLICT: o desenho atual não funciona como está

| ID | Problema | Por quê | Proposta |
| --- | --- | --- | --- |
| CONFLICT-01 (**resolvido: D68**) | **Pausa global com um contrato por negociação** | D41 prevê pausar "o sistema", mas cada `BeaconProxy` tem o próprio storage: um `Pausable` dentro do `Escrow` exigiria uma tx de pausa **por negociação**. O `AccessManager.setTargetClosed` tem o mesmo problema (um alvo por endereço) | pausa global num único lugar (`EscrowFactory.paused()`), consultada por toda instância de `Escrow`, `ReceivableNFT` e `IdentityRegistry`. Uma tx do Safe pausa tudo |
| CONFLICT-02 (**resolvido: D62**) | **`AccessManager` com alvos criados dinamicamente** | o modificador `restricted` do `AccessManaged` exige configurar no `AccessManager` os papéis **de cada endereço alvo**. Cada negociação nova exigiria uma tx de admin, e a factory precisaria ser admin do `AccessManager` (poder excessivo) | as instâncias de `Escrow` consultam `accessManager.hasRole(roleId, msg.sender)` e exigem atraso de execução zero. `restricted` fica só para contratos fixos (factory, NFT, registry, anchor) |

## OPEN: falta decisão

| ID | Assunto | Por que importa | Opções |
| --- | --- | --- | --- |
| OPEN-01 (**resolvido: D139**) | Versões fixadas | — | solc 0.8.39, Osaka, OpenZeppelin 5.7.0, EntryPoint v0.7.0 (`../setup-report.md`) |
| OPEN-03 (**resolvido: D63**) | Tipos de ativo nas contrapartidas on-chain | — | ERC-20 + ERC-721 |
| OPEN-04 (**resolvido: D64**) | Taxa aplicada | — | fotografada na criação |
| OPEN-05 (**resolvido: D65, D69**) | Valor de `MAX_FEE_BPS` | — | teto = taxa inicial = 100 bps |
| OPEN-06 (**resolvido: D66**) | Voucher de negociação cancelada off-chain | — | `revokeVoucher(escrowId)` pelo `TERMS_APPROVER` |
| OPEN-07 (**resolvido: D70**) | Negociação com as duas contrapartidas off-chain | — | permitida, como orquestração da liberação fiat pelo banco |
| OPEN-08 (**resolvido: D67**) | Árbitro que perde o papel com disputa aberta | — | `resolveDispute` exige `ARBITER` |
| OPEN-09 (**resolvido: D71**) | Substituição do árbitro revogado com disputa aberta | — | substituto nomeado via timelock; o prazo de 24 dias continua |

## PROPOSED: proposta deste LLD, aguardando aprovação

Aprovadas em 2026-12-11: PROP-01, PROP-02, PROP-06, PROP-07, PROP-08 e PROP-10 (**D72**); PROP-09, PROP-11 e
PROP-12 (**D73**, ajustada pela D77 para o BRL). PROP-13 foi **substituída** pela D73: o `AuditAnchor` é UUPS.
PROP-03, PROP-04 e PROP-05 (regras de depósito) foram **substituídas** pelo modelo do token BRL: o pagamento é
emitido pelo escrow (PROP-14), e só a entrega on-chain é depositada pelo vendedor (PROP-16).

## OPEN: on-ramp e off-ramp (fluxo descrito pelo usuário)

Exemplo do usuário: um PlayStation 5 vendido por R$ 5.000. O comprador paga por Pix ou cartão parcelado; o valor é
convertido em stablecoin (BRL ou USDT) e depositado no escrow; quando tudo estiver ok, o vendedor recebe e converte
de volta para moeda fiduciária.

**Simplificado pelo modelo do token de recibo BRL (D75–D80):** OPEN-10 a OPEN-14 deixaram de existir. Não há
on-ramp nem off-ramp, não há câmbio, a emissão vai direto no escrow, o vendedor recebe por Pix e o MVP é só Pix.

Resolvidos em 2026-12-11: OPEN-15 (**D84**, smart account com passkey), OPEN-16 (**D85**, D70 aposentada), OPEN-17
(**D81**, Pix confirmado e conciliado antes da emissão) e OPEN-18 (**D83**, 6 casas decimais).

## OPEN: consequências da D81 e da D84

Resolvidos em 2026-12-11: OPEN-19 (**D86**), OPEN-20 (**D87**), OPEN-22 (**D88**), OPEN-23 (**D89**); PROP-17 e
PROP-18 aprovadas (**D90**). OPEN-21 **resolvida pela D138**: Besu e Anvil em Osaka, com o precompile P-256
conferido por teste. OPEN-24 resolvida pela D107.

| ID | Assunto | Por que importa |
| --- | --- | --- |
| OPEN-24 (**resolvido: D107**, Safe + módulos; análise em `smart-account-options.md`) | Implementação da smart account (terceiro auditado com assinante P-256 e módulo de recuperação com atraso cancelável) | escrever uma conta própria é muito código crítico; escolher entre implementações existentes na etapa de configuração, conferindo auditoria e versão |
| OPEN-19 | O que o signer confere como **prova de conciliação** (D81) | se for só um id enviado pela escrow-api, uma API comprometida inventa o id. Para valer, a prova precisa ser assinada por quem concilia (sistema do banco), com uma chave que a escrow-api não tem |
| OPEN-20 | Padrão da smart account (D84) | quem só tem passkey não tem chave secp256k1, então EIP-7702 (que parte de uma EOA) não se aplica. ERC-4337 exige EntryPoint, bundler e paymaster; uma conta própria com relayer exige mais código nosso |
| OPEN-21 | Verificação da assinatura da passkey on-chain | passkeys assinam em P-256 (secp256r1), não em secp256k1. A verificação barata depende de um precompile que existe ou não conforme o hardfork da rede (Anvil, Besu); sem ele, a verificação em Solidity custa muito mais gás. **Precisa ser conferido nas versões escolhidas** (OPEN-01) |
| OPEN-22 | Quem paga o gás das partes | a parte não tem ETH; alguém patrocina (paymaster da plataforma), e isso cria mais uma chave e mais uma política de assinatura |
| OPEN-23 | Recuperação de passkey perdida | celular perdido = conta perdida, com BRL e NFT dentro de negociações. Recuperação por guardião (plataforma) com atraso reintroduz um poder da plataforma sobre a conta |

## PROPOSED: consequências da D83 e da D84

| ID | Regra proposta | Motivo |
| --- | --- | --- |
| PROP-17 | Valores em BRL sempre múltiplos de 10⁴ unidades (R$ 0,01); a taxa é arredondada **para baixo ao centavo**: `fee = (amount * feeBps / 10_000) / 1e4 * 1e4` | com 6 casas e Pix em centavos, nenhum valor de liquidação fica com fração de centavo que o Pix não paga |
| PROP-18 | Assinaturas das partes verificadas por **ERC-1271** (`SignatureChecker`), não só por ECDSA: o aceite do vendedor (D74) vem de uma smart account | uma smart account não tem chave ECDSA própria; quem diz se a assinatura vale é o próprio contrato da conta |

## PROPOSED: surgidas ao montar o catálogo de funções

Aprovadas em 2026-12-11: PROP-19 e PROP-21 (**D91**). PROP-20 segue **PROPOSED**.

## PROPOSED e OPEN: surgidas ao montar os catálogos de storage, transições e chamadas

Resolvidas em 2026-12-11: PROP-20, PROP-22, PROP-23, PROP-24 e PROP-25 (**D92**); OPEN-25 (**D93**); OPEN-26
(**D94**).

## OPEN: surgidas nos fluxos

Resolvidas em 2026-12-12: OPEN-27 (**D96**, bootstrap), OPEN-28 (**D97**, só o Safe executa). A checagem de saldo de
BRL recebido no `fundPayment` (C07) não foi aprovada e segue **PROPOSED**.

| ID | Assunto | Por que importa |
| --- | --- | --- |
| OPEN-27 | Quem configura os papéis no deploy | o usuário não aprovou o admin temporário da conta de deploy; alternativas: contrato de bootstrap atômico ou Timelock como admin desde o início |
| OPEN-29 | Devolução da entrega on-chain no reembolso | se o token bloquear a devolução ao vendedor (lista de bloqueio, token pausado), o `refund` inteiro reverte e o comprador também fica sem o Pix de volta. Alternativa: padrão *pull* (a devolução fica registrada e o vendedor a retira depois) |
| OPEN-28 | Quem executa operações maduras do timelock | só o Safe, ou qualquer conta depois das 48 h |

Resolvido em 2026-12-12: OPEN-29 (**D99**, padrão *pull*).

## OPEN: surgidas nos fluxos de governança

| ID | Assunto | Por que importa |
| --- | --- | --- |
| OPEN-30 | Como o Safe **revoga** um papel sem atraso (D41) sem também poder **conceder** sem atraso | no `AccessManager`, quem administra um papel pode conceder e revogar. Se o admin dos papéis operacionais for o Timelock, o Safe não revoga na hora; se for o Safe, ele também concede na hora, o que contraria a D41. Proposta: o Safe administra os papéis operacionais, com `grantDelay` de 48 h configurado em cada um. A revogação é imediata; uma concessão só vale 48 h depois, e o `hasRole` devolve falso até lá |
| PROP-26 | Reemissão de voucher só para voucher **vencido** (`Unused`), nunca para revogado | negociação cancelada não volta pela porta dos fundos |
| PROP-27 | `withdrawReturnedDelivery(address to)`: o vendedor escolhe o destino | vendedor bloqueado pelo próprio token consegue retirar para outro endereço dele |
| PROP-28 | Allowlist recusa ativo nulo, sem código ou igual ao `BrlToken` | evita configurar um ativo que nunca funcionaria |
| PROP-29 | Migração de upgrade UUPS por `reinitializer(versão + 1)` na mesma tx do `upgradeToAndCall` | se a migração falhar, o upgrade inteiro reverte |

Resolvidos em 2026-12-12: OPEN-30 (**D101**); PROP-26, PROP-28 e PROP-29 (**D102**); PROP-27 **rejeitada**
(**D105**): o destino da devolução é sempre o vendedor, para não contornar bloqueio do emissor do token.

| ID | Assunto | Por que importa |
| --- | --- | --- |
| PROP-30 | `EscrowPaymaster` imutável; troca do signer de patrocínio, teto de custo e saques via Timelock | o depósito fica no `EntryPoint` em nome do endereço do paymaster; lógica mínima, sem motivo para proxy |
| OPEN-31 | `minSetback` do `AccessManager` | pelo que se conhece da série 5.x, mudanças de `grantDelay` só valem depois do `minSetback` (5 dias por padrão). Se confirmado na versão fixada, por 5 dias depois do deploy o Safe ainda concede papéis na hora. Opções: aceitar a janela, ou estender o `AccessManager` com `minSetback` menor (contrato próprio de terceiros modificado) |

| ID | Tipo | Regra proposta ou lacuna | Motivo |
| --- | --- | --- | --- |
| PROP-22 | PROPOSED | Endereços fixos (factory, `AccessManager`, BRL, NFT, `IdentityRegistry`, Timelock) **imutáveis na implementação**, e não em storage | leitura sem SLOAD; trocar um deles exige upgrade com timelock, o que é o comportamento desejado |
| PROP-23 | PROPOSED | `resolveDispute(DeliveryFulfilled)` exige o pagamento cumprido; sem BRL emitido, o árbitro só pode decidir `Refund` | não existe liquidação sem dinheiro no escrow |
| PROP-24 | PROPOSED | `openDispute` em `Active` só antes do deadline (`now < deadline`) | sem corrida entre abrir disputa e reembolso depois do prazo |
| PROP-25 | PROPOSED | Saídas de ERC-721 (entrega ao comprador, devolução ao vendedor) com `transferFrom`, sem callback | sem reentrância pelo `onERC721Received` do destino |
| OPEN-25 | OPEN | Ordem de deploy: a implementação do `Escrow` precisa do endereço da factory, a factory precisa do Beacon e o Beacon precisa da implementação | resolver no fluxo de deploy: endereço previsto da factory, ou Beacon configurado uma única vez depois |
| OPEN-26 | OPEN | Pausa × prazo de arbitragem: durante a pausa, o árbitro não decide, mas os 24 dias continuam correndo | uma pausa longa leva disputas ao reembolso por prazo vencido; alternativa: descontar o tempo pausado do prazo |

## PROPOSED: detalhamento da P27 (carência e MED) e da P28 (beacon por grupo), em 2026-12-12

Decididos pelo usuário: carência on-chain fotografada na criação, 5 dias no laboratório (**D133**); reversão restrita
de negociação não liquidada, com maker-checker e Pix de volta à conta de origem (**D135**); beacon por grupo já no
MVP (**D122**). O detalhe abaixo foi **aprovado em 2026-12-12 (D136)**; a P33 foi resolvida pela **D137**.

| ID | Regra proposta | Motivo |
| --- | --- | --- |
| PROP-31 | A carência também vale no `resolveDispute(DeliveryFulfilled)` (`SettlementHoldActive`) | a decisão pela entrega liquida pelo mesmo caminho do `settle`; sem a checagem, abrir uma disputa seria um atalho para liquidar antes do fim da carência |
| PROP-32 | Carência em tempo real, **sem** descontar pausa; limites de 1 a 30 dias no `setSettlementHold` | o MED corre no relógio do mundo, não no do contrato; o mínimo impede zerar a proteção e o máximo impede travar o vendedor indefinidamente |
| PROP-33 | O `groupId` vai **assinado no voucher** e precisa ser o grupo ativo na criação | o endereço CREATE2 depende do beacon do grupo, e a API calcula o endereço antes da criação (D25); trocar o grupo ativo invalida os vouchers antigos, que são reemitidos (D61) |
| PROP-34 | `reversePayment` **bloqueada** durante a pausa | a pausa é o modo de incidente: nenhum papel privilegiado move negociação enquanto a causa não é conhecida. O MED tem prazo de dias, e a pausa é de horas |
| PROP-35 | O signer só assina a reversão se o `pixId` da ordem do banco for o **mesmo** da prova de conciliação que financiou aquele escrow (`used_conciliation_proofs`, D131) | uma ordem real sobre outro Pix não serve para cancelar uma negociação qualquer |
| PROP-36 | Os beacons dos grupos são criados **pela própria factory**, com dono = `TIMELOCK` imutável; o `createGroup` exige que a implementação declare `FACTORY() == address(this)` | nenhum beacon com dono errado e nenhuma implementação de outra factory entra num grupo; não existe função para registrar um beacon de fora |
| PROP-37 | A implementação do `Escrow` expõe `VERSION()` (constante); upgrade de um grupo segue o fluxo `governance/upgrade`, por grupo | versão rastreável on-chain sem estado extra na factory |
| PROP-38 | O NFT do recebível fica **travado durante a carência**, além de em `Disputed` e na janela de 3 dias (D60) | quem compra o recebível nesse período compra o risco de reversão por MED; travar evita vender um recebível que ainda pode desaparecer |

| ID | Regra proposta | Motivo |
| --- | --- | --- |
| PROP-19 | **Sem endereço de tesouraria on-chain.** Com o pagamento sempre em BRL (D85), a taxa é queimada junto e lançada pelo banco fora da chain (D77); nenhum token sai do escrow para a tesouraria | menos um parâmetro de governança e menos uma transferência; a D17 passa a valer fora da chain |
| PROP-20 | Entrega em ERC-721 depositada com `transferFrom` e conferida por `ownerOf`; o `Escrow` **não** implementa `onERC721Received` | sem callback de recebimento: menos uma porta de reentrância |
| PROP-21 | Política de pausa por função: **bloqueadas** `createEscrow`, `fundPayment`, `depositDelivery`, `attest`, `settle`, `releaseHeldPayment`, `openDispute`, `resolveDispute`, `setKyc` e a transferência do NFT; **liberadas** `refund` (D55), `revokeKyc`, `revokeVoucher` e `anchor` | a pausa para tudo o que move valor ou cria compromisso, mas não impede sair, revogar acesso nem continuar a auditoria |

## PROPOSED: desenho do token BRL

| ID | Regra proposta | Motivo |
| --- | --- | --- |
| PROP-14 | A emissão passa **pelo escrow**: o `BRL_MINTER` chama `Escrow.fundPayment()`, que confere estado, contrapartida pendente e valor (D78), marca a contrapartida como cumprida e só então chama `BrlToken.mint(address(this), amount)`. O `BrlToken` só aceita `mint` de escrow registrado na factory | a regra da D78 fica num lugar só (o escrow); a chave de emissão não consegue emitir para fora de um escrow |
| PROP-15 | `BrlToken` é um ERC-20 restrito e **UUPS** sob o mesmo timelock; `transfer`, `transferFrom` e `approve` revertem; só existem `mint` (por escrow) e `burn` (pelo próprio escrow, sobre o próprio saldo) | nenhuma rota de circulação; regra de upgrade igual à dos outros contratos |
| PROP-16 | Contrapartida de pagamento sempre em BRL (6 ou 2 casas decimais: **OPEN-18**); contrapartida de entrega on-chain em ERC-20 ou ERC-721 da allowlist (D63), depositada pelo vendedor | o pagamento tem um caminho só; a entrega mantém a flexibilidade |

| ID | Regra proposta | Motivo |
| --- | --- | --- |
| PROP-01 | Storage em namespace ERC-7201 em todos os contratos atualizáveis (`Escrow`, `EscrowFactory`, `ReceivableNFT`, `IdentityRegistry`) | upgrade sem colisão de slots (D8, D20, D21) |
| PROP-02 | O `Escrow` guarda uma negociação só, com as duas contrapartidas em campos fixos (`payment`, `delivery`), sem mapping nem array | um proxy por negociação; sem loop, sem DoS por gás |
| PROP-03 | Sem moeda nativa: todas as funções são `nonpayable` | D47 fala em tokens da allowlist; ETH abriria um segundo caminho de transferência |
| PROP-04 | Depósito único e exato: `deposit` transfere `counterpart.amount` de uma vez; depósito parcial não existe | uma transição só (`Pending → Fulfilled`), sem saldo parcial a reconciliar |
| PROP-05 | Só o dono da contrapartida deposita: comprador na de pagamento, vendedor na de entrega | quem deve é quem entrega |
| PROP-06 | Fronteiras de tempo em segundos (`uint64`): `deposit` e `attest` se `block.timestamp < deadline`; `refund` em `Active` se `block.timestamp >= deadline`; trava do NFT se `block.timestamp >= deadline - 3 days`; `resolveDispute` se `block.timestamp < disputeOpenedAt + 24 days`; `refund` em `Disputed` se `>=` | fronteiras sem ambiguidade (`<` × `<=`) e sem sobreposição entre caminhos |
| PROP-07 | Identificadores: `escrowId` é `bytes32` (o UUID v7 cabe), é o salt do CREATE2 e o `tokenId` do NFT é `uint256(escrowId)` | um id só para negociação, endereço e recebível |
| PROP-08 | `IdentityRegistry` guarda, por endereço, só `validUntil` (`uint64`); KYC válido se `block.timestamp < validUntil`; revogar = `validUntil = 0` | expiração de KYC sem nova tx; nenhum dado pessoal |
| PROP-09 | `AuditAnchor.anchor(root, fromSeq, toSeq)` exige `fromSeq == lastToSeq + 1` e `toSeq >= fromSeq` | sem buraco nem repetição na cadeia ancorada |
| PROP-10 | KYC conferido na criação (partes), em cada transferência do NFT (destino) e no settle (detentor); **não** no depósito | o depósito só aceita o dono da contrapartida, que já passou por KYC na criação |
| PROP-11 | `releaseHeldPayment` pode ser chamado por qualquer conta | a regra está no contrato (detentor com KYC); quem chama não importa |
| PROP-12 | A taxa vai para a tesouraria no próprio settle, mesmo em `PaymentHeld` | a retenção é do valor do detentor, não da taxa |
| PROP-13 | `AuditAnchor` imutável | lógica mínima; trocar o contrato é trocar o endereço no backend, sem perder as raízes antigas |

## OPEN: surgidas na implementação

| ID | Assunto | Por que importa | Opções |
| --- | --- | --- | --- |
| OPEN-32 (**resolvido em 2026-12-12: opção (b), limite de 1.000.000 eventos por lote**, `Constants.AUDIT_MAX_BATCH_SIZE`, erro `BatchTooLarge`) | Limite de tamanho do lote no `AuditAnchor.anchor` (achado L-01 da revisão da issue #4) | uma chave `AUDIT_ANCHOR` comprometida pode ancorar uma faixa terminando em `type(uint64).max`; o `lastToSeq + 1` seguinte estoura e nenhuma âncora é aceita até um upgrade pelo Timelock. Hoje a defesa é a revogação imediata do papel pelo Safe (D101) e o alerta do `AuditVerifier` | (a) aceitar o risco, já que exige chave comprometida e tem recuperação por upgrade; (b) **limite por lote** (`toSeq - fromSeq < MAX_BATCH`, por exemplo 1.000.000 eventos), que impede o salto e exigiria 2^64 / MAX_BATCH transações para travar |
| OPEN-33 (**PROPOSED na issue #6**, aplicado no código: `Constants.RECEIVABLE_NAME` e `RECEIVABLE_SYMBOL`) | Nome e símbolo do `ReceivableNFT` | nenhum documento os definia; aparecem em carteiras e no explorer. Ficam no storage do ERC-721, então mudar depois exige um upgrade com `reinitializer` | **"Smart Escrow Receivable" / "SERCV"** (proposto); ou outro nome escolhido pelo produto antes do deploy em homolog |
