// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

// Tipos compartilhados do Smart Escrow (catalogo de funcoes do LLD, smart-escrow:
// docs/architecture/solidity/catalogs/functions.md). A ordem dos valores de cada enum faz parte da ABI: o indexer e o
// backend decodificam o uint8. Valor novo so entra no fim; nunca reordenar (test/unit/base/Types.t.sol prende a
// ordem).

// Ciclo de vida da negociacao (D51, D73, D135; uml/state/negociacao-on-chain.mmd).
enum State {
    Active,
    Ready,
    Disputed,
    PaymentHeld,
    Settled,
    Refunded
}

// Onde a contrapartida e cumprida: on-chain (deposito ou emissao do BRL) ou off-chain (atestacao, D40).
enum CounterpartKind {
    OnChain,
    OffChain
}

// Padrao do ativo de uma contrapartida on-chain (D63). None marca a entrega off-chain e o ativo fora da allowlist.
enum AssetStandard {
    None,
    ERC20,
    ERC721
}

// Decisao do arbitro (D54, D67).
enum Outcome {
    DeliveryFulfilled,
    Refund
}

// Motivo do reembolso, emitido no evento Refunded (D51, D54, D135).
enum RefundReason {
    DeadlinePassed,
    ArbiterDecision,
    ArbitrationExpired,
    PaymentReversed
}

// Situacao de um voucher na factory (D24, D66).
enum VoucherStatus {
    Unused,
    Used,
    Revoked
}

// Uma contrapartida da negociacao (PROP-02): o Escrow guarda duas, payment e delivery.
struct Counterpart {
    CounterpartKind kind;
    // payment: sempre ERC20 (BrlToken); delivery: ERC20, ERC721 ou None (off-chain)
    AssetStandard standard;
    // BrlToken no payment; ativo da allowlist na entrega on-chain; zero na entrega off-chain
    address asset;
    // valor (BRL com 6 casas, multiplo de CENT, PROP-17) ou tokenId do ERC-721
    uint256 amountOrId;
    bool fulfilled;
    // compromisso HMAC da evidencia, so na entrega off-chain (attest, D43)
    bytes32 evidenceCommitment;
}

// Voucher EIP-712 assinado pelo TERMS_APPROVER (D24, D46, D56, D64, D122). O aceite do vendedor e outro tipo
// EIP-712, SellerAcceptance(bytes32 escrowId, bytes32 termsCommitment) (D74).
struct Voucher {
    // salt do CREATE2 e tokenId do recebivel (D72)
    bytes32 escrowId;
    // smart account do comprador; precisa ser o msg.sender do createEscrow (D46)
    address buyer;
    // smart account do vendedor; assina o aceite (D74)
    address seller;
    // carteira com o papel ARBITER (D56)
    address arbiter;
    // HMAC dos termos; nenhum dado pessoal on-chain (D43)
    bytes32 termsCommitment;
    // BRL com 6 casas, multiplo de CENT
    uint256 paymentAmount;
    CounterpartKind deliveryKind;
    AssetStandard deliveryStandard;
    address deliveryAsset;
    uint256 deliveryAmountOrId;
    // prazo para cumprir as contrapartidas (D51)
    uint64 deadline;
    // validade do voucher (D61)
    uint64 voucherDeadline;
    // grupo de implementacao; precisa ser o grupo ativo (D122, PROP-33)
    uint32 groupId;
}
