// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

/// @title AccessManager roles
/// @notice Role ids of the Smart Escrow (LLD constants catalog, smart-escrow:
/// docs/architecture/solidity/catalogs/constants.md). The ids are arbitrary; what matters is that the contracts, the
/// backend, the signer and the deploy scripts share the same table. Changing an id breaks all of them.
/// @dev test/unit/base/Roles.t.sol pins every id and checks that they are unique.
library Roles {
    /// @notice Administrator of the AccessManager: the Timelock. Equal to OpenZeppelin's ADMIN_ROLE.
    uint64 internal constant ADMIN_ROLE = 0;
    /// @notice Mints BRL into the escrow after the Pix payment is reconciled (Escrow.fundPayment; D78, D81).
    uint64 internal constant BRL_MINTER = 1;
    /// @notice Attests an off-chain delivery (Escrow.attest; D40, D50).
    uint64 internal constant ATTESTOR = 2;
    /// @notice Settles on behalf of the platform, as an alternative to the parties (Escrow.settle; D53).
    uint64 internal constant SETTLER = 3;
    /// @notice Signs and revokes vouchers (EscrowFactory.createEscrow, revokeVoucher; D24, D66).
    uint64 internal constant TERMS_APPROVER = 4;
    /// @notice Registers and revokes KYC (IdentityRegistry.setKyc, revokeKyc).
    uint64 internal constant KYC_REGISTRAR = 5;
    /// @notice Anchors the audit trail roots (AuditAnchor.anchor; D28).
    uint64 internal constant AUDIT_ANCHOR = 6;
    /// @notice Approved arbiters (EscrowFactory.createEscrow, Escrow.resolveDispute; D56, D67).
    uint64 internal constant ARBITER = 7;
    /// @notice Emergency pause by the Safe, without delay (EscrowFactory.pause; D41, D68).
    uint64 internal constant PAUSER = 8;
    /// @notice Cancels operations scheduled in the AccessManager (Safe; D41).
    uint64 internal constant GUARDIAN = 9;
    /// @notice Admin of the operational roles 1 to 7 and 11 (Safe; D101).
    uint64 internal constant ROLE_ADMIN_SAFE = 10;
    /// @notice Reverses a payment after a Pix fraud claim (MED) (Escrow.reversePayment; D135).
    uint64 internal constant PAYMENT_REVERSER = 11;

    /// @notice Grant delay of the operational roles (1 to 7 and 11): a granted role only takes effect after it (D101).
    uint32 internal constant OPERATIONAL_GRANT_DELAY = 48 hours;
}
