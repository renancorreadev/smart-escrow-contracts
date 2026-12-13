# EscrowFactory.createEscrow

- ID: SC-ESCROWFACTORY-CREATEESCROW
- Status: IMPLEMENTED (`src/EscrowFactory.sol`, issue #7); revisão em
  `../../../security/reviews/2026-12-12-escrow-factory.md`; tipos e vetor EIP-712 em `../../eip712.md`
- Referências: D24, D25, D43, D46, D47, D52, D56, D61, D63, D64, D66, D68, D72, D74, D84, D90, D92, D122, D133;
  ADR 0001, ADR 0002, ADR 0018; T23, T24, T25, T52; I-C9
- Diagrama: `create-escrow.mmd`
- Responsabilidade: criar uma negociação a partir de um voucher aprovado pela plataforma e aceito pelo vendedor,
  num endereço determinístico, com inicialização atômica.
- Assinatura: `function createEscrow(Voucher calldata v, bytes calldata approverSig, bytes calldata sellerSig)
  external returns (address escrow)`
- Visibilidade, mutabilidade e modificadores (em ordem): `external`, nonpayable, `nonReentrant`, `whenNotPaused`.
  A ordem foi invertida na implementação (o lint exige `nonReentrant` primeiro); o efeito é o mesmo, porque
  `whenNotPaused` só lê.
- Chamador autorizado: a smart account do comprador (`msg.sender == v.buyer`), via `EntryPoint` (D87).
- Estados: não se aplica (a negociação ainda não existe). Pausa: **bloqueada** (D91).

## Entradas

| Campo | Tipo | Unidade e limite |
| --- | --- | --- |
| `v.escrowId` | `bytes32` | UUID v7 da API; salt do CREATE2 e `tokenId` (D72) |
| `v.buyer`, `v.seller`, `v.arbiter` | `address` | smart accounts (partes); carteira do árbitro |
| `v.termsCommitment` | `bytes32` | HMAC dos termos (D43) |
| `v.paymentAmount` | `uint256` | BRL com 6 casas; > 0 e múltiplo de `CENT` (D90) |
| `v.deliveryKind`, `v.deliveryStandard`, `v.deliveryAsset`, `v.deliveryAmountOrId` | — | on-chain: ativo da allowlist (D47, D63); off-chain: `None`, endereço zero, valor declarado em BRL |
| `v.deadline`, `v.voucherDeadline` | `uint64` | segundos; `deadline > voucherDeadline` |
| `v.groupId` | `uint32` | grupo de implementação em que a negociação nasce; precisa ser o grupo ativo (D122, PROP-33) |
| `approverSig` | `bytes` | ECDSA do `TERMS_APPROVER` (chave do HSM, secp256k1) |
| `sellerSig` | `bytes` | assinatura da smart account do vendedor (ERC-1271, passkey P-256 por dentro) |

## Pré-condições

| Nó | Condição | Erro |
| --- | --- | --- |
| C00 | sistema não pausado | `EnforcedPause()` |
| C01 | `msg.sender == v.buyer` | `NotBuyer(msg.sender)` |
| C02 | `block.timestamp < v.voucherDeadline` | `VoucherExpired(v.voucherDeadline)` |
| C03 | `voucherStatus[v.escrowId] == Unused` | `VoucherAlreadyUsed` ou `VoucherIsRevoked` |
| C04 | partes não nulas, distintas, árbitro fora das partes | `InvalidParties()` |
| C05 | `paymentAmount > 0` e múltiplo de `CENT` | `InvalidAmount` |
| C06 | `deadline > voucherDeadline` | `InvalidDeadline` |
| C16 | `v.groupId == activeGroupId` | `GroupNotActive(groupId, activeGroupId)` |
| C07–C10 | entrega on-chain: ativo e padrão na allowlist, valor > 0 se ERC-20; entrega off-chain: `None`, endereço zero, valor > 0 e múltiplo de `CENT` | `DeliveryAssetNotAllowed` ou `InvalidAmount` |
| C11 | assinatura do voucher recupera um `TERMS_APPROVER` com atraso zero | `InvalidApproverSignature()` |
| C12 | aceite do vendedor válido por ERC-1271 sobre `SellerAcceptance(escrowId, termsCommitment)` | `InvalidSellerSignature()` |
| C13 | árbitro com `ARBITER` e atraso zero | `ArbiterNotAuthorized` |
| C14 | comprador e vendedor com KYC válido | `PartyNotVerified(party)` |

## Effects, interactions e eventos

| Nó | Ação |
| --- | --- |
| E01 | `voucherStatus[escrowId] = Used` **antes** de qualquer criação: uma reentrada pela `isValidSignature` já encontraria o voucher usado, e o `nonReentrant` bloqueia de qualquer forma |
| S05 | `feeSnapshot = feeBps` (D64) e `holdSnapshot = settlementHold` (D133): os dois valem para a negociação inteira, mesmo que a governança mude depois |
| S06 | `groupBeacon = beaconOf[v.groupId]` (D122) |
| I05 | `new BeaconProxy{salt: escrowId}(groupBeacon, "")`: sem dados de inicialização, o hash do código depende só do beacon do grupo, e o endereço é calculável fora da chain com `(escrowId, groupId)` (D25) |
| C15 | confere o endereço criado contra `predictEscrowAddress(escrowId, groupId)` (assert de sanidade) |
| E02 | `groupOf[escrow] = groupId` **antes** do `initialize`: o `ReceivableNFT.mint` confere `factory.isEscrow(msg.sender)`, que é `groupOf[account] != 0` |
| I06 | `Escrow(escrow).initialize(v, feeSnapshot, holdSnapshot)`: grava a negociação e faz o mint do NFT ao vendedor (`flows/escrow/initialize`) |
| V01 | `EscrowCreated(escrowId, escrow, buyer, seller, arbiter, termsCommitment, feeSnapshot, deadline, groupId, holdSnapshot)`, emitido pelo proxy da factory. O indexer recalcula o CREATE2 com o beacon do `groupId` do evento |

## Pós-condições e invariantes

- Existe um contrato em `CREATE2(factory, escrowId, beacon do grupo)`, registrado em `groupOf`, em `Active`, com o
  NFT do recebível na smart account do vendedor, preso para sempre ao grupo em que nasceu (D122).
- O voucher não pode ser usado de novo (I-C9). Qualquer revert desfaz tudo, inclusive o `Used`.

## Cenários de ataque e falha

| Cenário | Resultado |
| --- | --- |
| Front-running: outra conta copia o voucher e o aceite do mempool | `NotBuyer` (C01, D46) |
| Replay em outra chain ou outra factory | o domínio EIP-712 inclui `chainId` e o endereço da factory: a assinatura não confere (C11) |
| Voucher revogado depois do cancelamento off-chain | `VoucherIsRevoked` (D66) |
| Assinatura com `s` alto (maleabilidade) | `ECDSA.tryRecover` rejeita |
| Vendedor nunca aceitou | `InvalidSellerSignature` (D74) |
| Smart account do vendedor reentra pela `isValidSignature` | chamada via `staticcall` (não muda estado), `nonReentrant` e voucher já marcado |
| Endereço CREATE2 já ocupado | revert do CREATE2 (R15): o mesmo `escrowId` não cria duas negociações |
| `TERMS_APPROVER` revogado em emergência (D41) | vouchers assinados por ele deixam de valer na hora (C11 consulta `hasRole` no momento da criação) |
| Governança troca o grupo ativo com vouchers emitidos | `GroupNotActive`: o voucher antigo não cria negociação num grupo que não está mais ativo; a API reemite (D61) |
| Voucher com `groupId` de um grupo com defeito conhecido | o grupo não é o ativo, então não cria; o comprador nunca escolhe o grupo, porque ele está assinado no voucher |

## Testes

| Camada | Arquivo | O que cobre |
| --- | --- | --- |
| BTT | `test/integration/concrete/escrow-factory/create-escrow/` | um teste por nó C00–C16 (cada ramo com todas as variantes do erro), sucesso com entrega off-chain, ERC-20, ERC-721 e vendedor smart account (ERC-1271) |
| Unit e fuzz | `test/unit/escrow-factory/EscrowFactory.t.sol` | vetor EIP-712, replay em outra chain e outra factory, assinatura com `s` alto, reentrância pela `isValidSignature`, limite de 1 centavo, fuzz do endereço previsto por grupo, da regra de valor e da codificação do voucher |
| Invariantes | `test/invariant/escrow-factory/EscrowFactory.invariant.t.sol` | I-C9 (cada `escrowId` no máximo uma vez, nunca de voucher revogado nem com o sistema pausado) e I-C19 (negociação presa ao grupo) |

Nesta entrega, a implementação do `Escrow` é um mock (`MockEscrowImplementation`), que grava o snapshot e faz o
mint do recebível como o `Escrow` real fará (#8).

## Questões em aberto

- Conferido no OpenZeppelin 5.7.0: `ECDSA.tryRecover` devolve `(address, RecoverError, bytes32)` e rejeita `s` alto;
  `SignatureChecker.isValidSignatureNow` cobre EOA e ERC-1271 (OPEN-01 fechada para estas funções).
- Custo de gás da `isValidSignature` da smart account com passkey P-256 (OPEN-21, OPEN-24).

## Origem dos requisitos

| Nó | Regra | Origem | Status |
| --- | --- | --- | --- |
| C00 | bloqueada na pausa | D91 | APPROVED |
| C01 | `msg.sender == v.buyer` | D46 | APPROVED |
| C02, C03 | validade e uso único do voucher, revogação | D24, D61, D66 | APPROVED |
| C04 | regras de partes distintas | D95 | APPROVED |
| C05, C10 | múltiplo de `CENT` | D90 | APPROVED |
| C06 | `deadline > voucherDeadline` | D95 | APPROVED |
| C08 | allowlist de ERC-20 e ERC-721 | D47, D63 | APPROVED |
| C11 | voucher do `TERMS_APPROVER` | D24, D62 | APPROVED |
| C12 | aceite do vendedor por ERC-1271 | D74, D90 | APPROVED |
| C13 | árbitro com `ARBITER` | D56 | APPROVED |
| C14 | KYC das partes na criação | D72 (PROP-10) | APPROVED |
| I05 | `BeaconProxy` por CREATE2 sem dados de init | D25 | APPROVED |
| S05 | taxa fotografada | D64 | APPROVED |
| E02 | registro antes do `initialize` | D95 | APPROVED |
| C16, S06 | beacon por grupo; negociação presa ao grupo | D122 | APPROVED |
| C16 | `groupId` assinado no voucher e igual ao grupo ativo | D136 (PROP-33) | APPROVED |
| S05 | carência fotografada na criação | D133 | APPROVED |
