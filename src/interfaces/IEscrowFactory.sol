// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {AssetStandard, Voucher, VoucherStatus} from "../types/EscrowTypes.sol";

/// @title Deal factory
/// @notice Validates the EIP-712 voucher and the seller's acceptance, creates each deal as a BeaconProxy via CREATE2 in
/// the active group, and holds the global configuration: fee, settlement hold, delivery asset allowlist and pause
/// (D24, D25, D68, D74, D122).
/// @dev Deployed paused until the deployment is verified (D118). Governed by the Timelock; paused by the Safe without
/// delay.
interface IEscrowFactory {
    /// @notice A deal was created.
    event EscrowCreated(
        bytes32 indexed escrowId,
        address indexed escrow,
        address indexed buyer,
        address seller,
        address arbiter,
        bytes32 termsCommitment,
        uint16 feeBps,
        uint64 deadline,
        uint32 groupId,
        uint32 settlementHold
    );
    /// @notice An implementation group was created, with its own beacon (D122).
    event GroupCreated(uint32 indexed groupId, address beacon, address implementation);
    /// @notice Group in which the next deals are created.
    event ActiveGroupChanged(uint32 oldGroupId, uint32 newGroupId);
    /// @notice Settlement hold of the next deals (D133).
    event SettlementHoldUpdated(uint32 oldHold, uint32 newHold);
    /// @notice Voucher of a deal cancelled off-chain (D66).
    event VoucherRevoked(bytes32 indexed escrowId);
    /// @notice Fee of the next deals (D64).
    event FeeUpdated(uint16 oldFeeBps, uint16 newFeeBps);
    /// @notice A delivery asset was added to or removed from the allowlist (D47).
    event DeliveryAssetUpdated(address indexed asset, AssetStandard standard, bool allowed);

    /// @notice `msg.sender` is not the voucher's buyer (D46).
    error NotBuyer(address caller);
    /// @notice The voucher has expired.
    error VoucherExpired(uint64 voucherDeadline);
    /// @notice The voucher was already used.
    error VoucherAlreadyUsed(bytes32 escrowId);
    /// @notice The voucher was revoked.
    error VoucherIsRevoked(bytes32 escrowId);
    /// @notice The signature does not recover a TERMS_APPROVER.
    error InvalidApproverSignature();
    /// @notice Invalid seller acceptance (ERC-1271; D74, D90).
    error InvalidSellerSignature();
    /// @notice The arbiter lacks the ARBITER role (D56).
    error ArbiterNotAuthorized(address arbiter);
    /// @notice The buyer or the seller has no valid KYC.
    error PartyNotVerified(address party);
    /// @notice Zero address, buyer equal to seller, or an arbiter who is a party (D95).
    error InvalidParties();
    /// @notice The delivery asset is not allowlisted (D47).
    error DeliveryAssetNotAllowed(address asset);
    /// @notice Zero amount or not a multiple of CENT (D90).
    error InvalidAmount(uint256 amount);
    /// @notice Deadline in the past or before the voucher expiry (D95).
    error InvalidDeadline(uint64 deadline);
    /// @notice Fee above MAX_FEE_BPS (D69).
    error FeeAboveMax(uint16 feeBps);
    /// @notice Zero asset, the BrlToken itself, or an address without code (D102).
    error InvalidAsset(address asset);
    /// @notice Standard other than ERC20 or ERC721 (D63).
    error InvalidStandard(AssetStandard standard);
    /// @notice Voucher for a group that is not the active one (D122, PROP-33).
    error GroupNotActive(uint32 groupId, uint32 activeGroupId);
    /// @notice The group has no beacon.
    error UnknownGroup(uint32 groupId);
    /// @notice Switching to the group that is already active.
    error GroupAlreadyActive(uint32 groupId);
    /// @notice Implementation without code or bound to another factory (PROP-36).
    error InvalidImplementation(address implementation);
    /// @notice Settlement hold outside [MIN_SETTLEMENT_HOLD, MAX_SETTLEMENT_HOLD] (PROP-32).
    error InvalidSettlementHold(uint32 hold);
    /// @notice Zero address given to the constructor or to `initialize`.
    error InvalidAccount(address account);

    /// @notice Creates the deal of voucher `v` as a BeaconProxy via CREATE2 and initializes it in the same
    /// transaction.
    /// @dev Called by the buyer; blocked by the pause. Marks the voucher as used and mints the receivable to the
    /// seller.
    /// @param v Deal voucher.
    /// @param approverSig EIP-712 signature of the voucher by a TERMS_APPROVER.
    /// @param sellerSig Seller's EIP-712 acceptance (SellerAcceptance), checked through ERC-1271.
    /// @return escrow Address of the deal, equal to `predictEscrowAddress(v.escrowId, v.groupId)`.
    function createEscrow(Voucher calldata v, bytes calldata approverSig, bytes calldata sellerSig)
        external
        returns (address escrow);

    /// @notice Revokes a voucher that was not used yet (D66).
    /// @dev TERMS_APPROVER role; allowed while paused.
    /// @param escrowId Deal id of the voucher.
    function revokeVoucher(bytes32 escrowId) external;

    /// @notice Global pause of the system (D41, D68).
    /// @dev PAUSER role (Safe), without delay.
    function pause() external;

    /// @notice Lifts the global pause and adds the paused time to `totalPausedDuration` (D94).
    /// @dev Timelock only.
    function unpause() external;

    /// @notice Fee of the next deals; open deals keep the fee captured at creation (D64).
    /// @dev Timelock only; `newFeeBps <= MAX_FEE_BPS`.
    /// @param newFeeBps New fee in basis points.
    function setFeeBps(uint16 newFeeBps) external;

    /// @notice Adds a delivery asset to, or removes it from, the allowlist (D47, D63).
    /// @dev Timelock only.
    /// @param asset Asset contract.
    /// @param standard ERC20 or ERC721.
    /// @param allowed True to add.
    function setDeliveryAssetAllowed(address asset, AssetStandard standard, bool allowed) external;

    /// @notice Creates an implementation group with a new beacon owned by the Timelock (D122, PROP-36).
    /// @dev Timelock only.
    /// @param implementation Escrow implementation bound to this factory.
    /// @return groupId Id of the new group.
    function createGroup(address implementation) external returns (uint32 groupId);

    /// @notice Sets the group in which the next deals are created (D122).
    /// @dev Timelock only.
    /// @param groupId Existing group, different from the active one.
    function setActiveGroup(uint32 groupId) external;

    /// @notice Settlement hold of the next deals (D133).
    /// @dev Timelock only; within [MIN_SETTLEMENT_HOLD, MAX_SETTLEMENT_HOLD].
    /// @param newHold New settlement hold, in seconds.
    function setSettlementHold(uint32 newHold) external;

    /// @notice Address that deal `escrowId` will have in group `groupId` (the same computation as the signer and the
    /// indexer).
    /// @param escrowId Deal id (CREATE2 salt).
    /// @param groupId Implementation group.
    /// @return escrow Predicted address.
    function predictEscrowAddress(bytes32 escrowId, uint32 groupId) external view returns (address escrow);

    /// @notice Whether `account` is a deal created by this factory.
    /// @param account Address queried.
    /// @return registered True if `groupOf(account) != 0`.
    function isEscrow(address account) external view returns (bool registered);

    /// @notice Group of deal `escrow` (zero if it is not a deal of this factory).
    function groupOf(address escrow) external view returns (uint32 groupId);

    /// @notice Beacon of group `groupId` (zero if it does not exist).
    function beaconOf(uint32 groupId) external view returns (address beacon);

    /// @notice Number of groups created.
    function groupCount() external view returns (uint32 count);

    /// @notice Group in which the next deals are created.
    function activeGroupId() external view returns (uint32 groupId);

    /// @notice Settlement hold of the next deals, in seconds.
    function settlementHold() external view returns (uint32 hold);

    /// @notice Fee of the next deals, in basis points.
    function feeBps() external view returns (uint16 fee);

    /// @notice Fee cap, in basis points (D69).
    function MAX_FEE_BPS() external view returns (uint16 maxFee);

    /// @notice Standard under which `asset` is allowlisted (None if it is not).
    function deliveryAssets(address asset) external view returns (AssetStandard standard);

    /// @notice Status of the voucher of deal `escrowId`.
    function voucherStatus(bytes32 escrowId) external view returns (VoucherStatus status);

    /// @notice EIP-712 digest of the voucher, the same one the signer signs.
    /// @param v Voucher.
    /// @return digest Typed hash of the voucher in this factory's domain.
    function hashVoucher(Voucher calldata v) external view returns (bytes32 digest);

    /// @notice Whether the system is paused (D68). Queried by every deal and satellite contract.
    function paused() external view returns (bool isPaused);

    /// @notice Total time, in seconds, the system has been paused, including an ongoing pause (D94).
    /// @dev The arbitration period excludes this time; the settlement hold does not.
    function totalPausedDuration() external view returns (uint64 duration);
}
