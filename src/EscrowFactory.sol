// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {
    AccessManagedUpgradeable
} from "@openzeppelin/contracts-upgradeable/access/manager/AccessManagedUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {UUPSUpgradeable} from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {EIP712Upgradeable} from "@openzeppelin/contracts-upgradeable/utils/cryptography/EIP712Upgradeable.sol";
import {IAccessManager} from "@openzeppelin/contracts/access/manager/IAccessManager.sol";
import {BeaconProxy} from "@openzeppelin/contracts/proxy/beacon/BeaconProxy.sol";
import {UpgradeableBeacon} from "@openzeppelin/contracts/proxy/beacon/UpgradeableBeacon.sol";
import {Create2} from "@openzeppelin/contracts/utils/Create2.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {SignatureChecker} from "@openzeppelin/contracts/utils/cryptography/SignatureChecker.sol";

import {IEscrow} from "./interfaces/IEscrow.sol";
import {IEscrowFactory} from "./interfaces/IEscrowFactory.sol";
import {IIdentityRegistry} from "./interfaces/IIdentityRegistry.sol";
import {Constants} from "./libraries/Constants.sol";
import {Roles} from "./libraries/Roles.sol";
import {AssetStandard, CounterpartKind, Voucher, VoucherStatus} from "./types/EscrowTypes.sol";

/// @title Deal factory
/// @notice Creates each deal from a voucher approved by the platform (TERMS_APPROVER) and accepted by the seller, as a
/// BeaconProxy at a deterministic CREATE2 address, initialized in the same transaction (D24, D25, D74). Holds the
/// global configuration read by every deal: pause (D68), fee (D64, D69), settlement hold (D133), delivery asset
/// allowlist (D47) and the implementation groups, one UpgradeableBeacon each, owned by the Timelock (D122, PROP-36).
/// @dev UUPS behind an ERC1967Proxy, administered through the AccessManager:
/// - `pause` is bound to PAUSER (Safe, no delay); `revokeVoucher` to TERMS_APPROVER; every other restricted function
///   keeps the default ADMIN_ROLE, held by the Timelock (D96, D97);
/// - `createEscrow` is not `restricted`: the caller must be the voucher's buyer (D46);
/// - deployed paused (D118): nothing is created until the role configuration is verified and the Timelock unpauses.
/// @custom:security Trust: the TERMS_APPROVER key signs vouchers (checked with `hasRole` at creation, so a revoked
/// signer stops working at once); the seller's account signs the acceptance (ERC-1271, STATICCALL); the IdentityRegistry
/// says who has KYC. The voucher is marked used before any external call that can run code, and `createEscrow` is
/// `nonReentrant`.
// `paused()` is implemented below as an override of PausableUpgradeable and IEscrowFactory; Slither misses it.
// slither-disable-next-line unimplemented-functions
contract EscrowFactory is
    Initializable,
    EIP712Upgradeable,
    PausableUpgradeable,
    ReentrancyGuard,
    AccessManagedUpgradeable,
    UUPSUpgradeable,
    IEscrowFactory
{
    /// @custom:storage-location erc7201:smartescrow.storage.EscrowFactory
    struct EscrowFactoryStorage {
        mapping(uint32 groupId => address beacon) beaconOf;
        uint32 groupCount;
        uint32 activeGroupId;
        uint16 feeBps;
        uint32 settlementHold;
        mapping(address asset => AssetStandard standard) deliveryAssets;
        mapping(address escrow => uint32 groupId) groupOf;
        mapping(bytes32 escrowId => VoucherStatus status) voucherStatus;
        uint64 pausedAt;
        uint64 accumulatedPause;
    }

    // keccak256(abi.encode(uint256(keccak256("smartescrow.storage.EscrowFactory")) - 1)) & ~bytes32(uint256(0xff))
    bytes32 private constant STORAGE_LOCATION = 0x521122ece98cf0fb5651e2417dcd4b0a810dbe09c5f23774d12faf16f6df3b00;

    /// @notice EIP-712 type of the voucher signed by a TERMS_APPROVER. Enums are encoded as uint8. The backend signer
    /// builds the same type (docs/lld/eip712.md has the fixed test vector).
    bytes32 public constant VOUCHER_TYPEHASH = keccak256(
        "Voucher(bytes32 escrowId,address buyer,address seller,address arbiter,bytes32 termsCommitment,"
        "uint256 paymentAmount,uint8 deliveryKind,uint8 deliveryStandard,address deliveryAsset,"
        "uint256 deliveryAmountOrId,uint64 deadline,uint64 voucherDeadline,uint32 groupId)"
    );
    /// @notice EIP-712 type of the seller's acceptance (D74).
    bytes32 public constant SELLER_ACCEPTANCE_TYPEHASH =
        keccak256("SellerAcceptance(bytes32 escrowId,bytes32 termsCommitment)");

    /// @inheritdoc IEscrowFactory
    uint16 public constant MAX_FEE_BPS = Constants.MAX_FEE_BPS;

    /// @notice Receivable NFT minted by every deal. Immutable in the implementation (PROP-22).
    address public immutable RECEIVABLE_NFT;
    /// @notice KYC registry of the parties (D72). Immutable in the implementation (PROP-22).
    IIdentityRegistry public immutable IDENTITY_REGISTRY;
    /// @notice BRL token, never accepted as a delivery asset (D102). Immutable in the implementation (PROP-22).
    address public immutable BRL_TOKEN;
    /// @notice Owner of every beacon this factory creates (PROP-36). Immutable in the implementation (PROP-22).
    address public immutable TIMELOCK;

    /// @param receivableNft ReceivableNFT proxy.
    /// @param identityRegistry IdentityRegistry proxy.
    /// @param brlToken BrlToken proxy.
    /// @param timelock TimelockController that owns the beacons.
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor(address receivableNft, address identityRegistry, address brlToken, address timelock) {
        if (receivableNft == address(0)) revert InvalidAccount(receivableNft);
        if (identityRegistry == address(0)) revert InvalidAccount(identityRegistry);
        if (brlToken == address(0)) revert InvalidAccount(brlToken);
        if (timelock == address(0)) revert InvalidAccount(timelock);
        RECEIVABLE_NFT = receivableNft;
        IDENTITY_REGISTRY = IIdentityRegistry(identityRegistry);
        BRL_TOKEN = brlToken;
        TIMELOCK = timelock;
        _disableInitializers();
    }

    /// @notice Initializes the proxy: EIP-712 domain, group 1 with the first Escrow implementation, initial fee and
    /// settlement hold, and the pause (D118).
    /// @param accessManager AccessManager that authorizes every restricted function.
    /// @param escrowImplementation First Escrow implementation (deployment step n10).
    /// @param initialFeeBps Initial fee, at most MAX_FEE_BPS (D65).
    /// @param initialSettlementHold Initial settlement hold, within its bounds (D133).
    function initialize(
        address accessManager,
        address escrowImplementation,
        uint16 initialFeeBps,
        uint32 initialSettlementHold
    ) external initializer {
        if (accessManager == address(0)) revert InvalidAccount(accessManager);
        __EIP712_init(Constants.EIP712_NAME, Constants.EIP712_VERSION);
        __Pausable_init();
        __AccessManaged_init(accessManager);

        _setFeeBps(initialFeeBps);
        _setSettlementHold(initialSettlementHold);
        uint32 groupId = _createGroup(escrowImplementation);
        _setActiveGroup(groupId);
        _pauseAndRecord();
    }

    /* ---------------------------------------------------------------- deal creation */

    /// @inheritdoc IEscrowFactory
    /// @dev Checks, in order: buyer, voucher status and expiry, content, group, delivery, approver signature, seller
    /// acceptance, arbiter role, KYC. Then the voucher is marked used, the proxy is created and registered, and only
    /// then initialized (the receivable mint checks `isEscrow`).
    function createEscrow(Voucher calldata v, bytes calldata approverSig, bytes calldata sellerSig)
        external
        nonReentrant
        whenNotPaused
        returns (address escrow)
    {
        EscrowFactoryStorage storage $ = _getStorage();
        if (msg.sender != v.buyer) revert NotBuyer(msg.sender);
        // Vouchers last minutes to days; validator timestamp drift (seconds, permissioned QBFT) does not matter.
        // slither-disable-next-line timestamp
        if (block.timestamp >= v.voucherDeadline) revert VoucherExpired(v.voucherDeadline); // forge-lint: disable-line(block-timestamp)
        _checkVoucherUnused($.voucherStatus[v.escrowId], v.escrowId);
        _checkContent($, v);
        _checkSignatures(v, approverSig, sellerSig);
        _checkArbiterAndKyc(v);

        $.voucherStatus[v.escrowId] = VoucherStatus.Used;
        uint16 feeSnapshot = $.feeBps;
        uint32 holdSnapshot = $.settlementHold;

        escrow = address(new BeaconProxy{salt: v.escrowId}($.beaconOf[v.groupId], ""));
        assert(escrow == _predict($, v.escrowId, v.groupId));
        $.groupOf[escrow] = v.groupId;

        IEscrow(escrow).initialize(v, feeSnapshot, holdSnapshot);
        _emitCreated(v, escrow, feeSnapshot, holdSnapshot);
    }

    /// @inheritdoc IEscrowFactory
    /// @dev Allowed while paused (D91). A race with createEscrow is settled by whichever transaction is mined first.
    function revokeVoucher(bytes32 escrowId) external restricted {
        EscrowFactoryStorage storage $ = _getStorage();
        _checkVoucherUnused($.voucherStatus[escrowId], escrowId);
        $.voucherStatus[escrowId] = VoucherStatus.Revoked;
        // forge-lint: disable-next-line(reentrancy-events)
        emit VoucherRevoked(escrowId);
    }

    /* ---------------------------------------------------------------- pause (D41, D68, D94) */

    /// @inheritdoc IEscrowFactory
    function pause() external restricted {
        _pauseAndRecord();
    }

    /// @inheritdoc IEscrowFactory
    /// @dev Adds the paused time to the accumulated total before lifting the pause.
    function unpause() external restricted {
        EscrowFactoryStorage storage $ = _getStorage();
        $.accumulatedPause += _now() - $.pausedAt;
        $.pausedAt = 0;
        _unpause();
    }

    /* ---------------------------------------------------------------- governance (Timelock) */

    /// @inheritdoc IEscrowFactory
    function setFeeBps(uint16 newFeeBps) external restricted {
        _setFeeBps(newFeeBps);
    }

    /// @inheritdoc IEscrowFactory
    /// @dev Removing an asset does not affect open deals: each one stored its own asset at initialization.
    function setDeliveryAssetAllowed(address asset, AssetStandard standard, bool allowed) external restricted {
        if (asset == address(0) || asset == BRL_TOKEN || asset.code.length == 0) revert InvalidAsset(asset);
        AssetStandard stored = AssetStandard.None;
        if (allowed) {
            if (standard != AssetStandard.ERC20 && standard != AssetStandard.ERC721) revert InvalidStandard(standard);
            stored = standard;
        }
        _getStorage().deliveryAssets[asset] = stored;
        // forge-lint: disable-next-line(reentrancy-events)
        emit DeliveryAssetUpdated(asset, stored, allowed);
    }

    /// @inheritdoc IEscrowFactory
    function createGroup(address implementation) external restricted returns (uint32 groupId) {
        return _createGroup(implementation);
    }

    /// @inheritdoc IEscrowFactory
    function setActiveGroup(uint32 groupId) external restricted {
        EscrowFactoryStorage storage $ = _getStorage();
        if ($.beaconOf[groupId] == address(0)) revert UnknownGroup(groupId);
        if (groupId == $.activeGroupId) revert GroupAlreadyActive(groupId);
        _setActiveGroup(groupId);
    }

    /// @inheritdoc IEscrowFactory
    function setSettlementHold(uint32 newHold) external restricted {
        _setSettlementHold(newHold);
    }

    /* ---------------------------------------------------------------- views */

    /// @inheritdoc IEscrowFactory
    function predictEscrowAddress(bytes32 escrowId, uint32 groupId) external view returns (address escrow) {
        EscrowFactoryStorage storage $ = _getStorage();
        if ($.beaconOf[groupId] == address(0)) revert UnknownGroup(groupId);
        return _predict($, escrowId, groupId);
    }

    /// @inheritdoc IEscrowFactory
    function isEscrow(address account) external view returns (bool registered) {
        return _getStorage().groupOf[account] != 0;
    }

    /// @inheritdoc IEscrowFactory
    function groupOf(address escrow) external view returns (uint32 groupId) {
        return _getStorage().groupOf[escrow];
    }

    /// @inheritdoc IEscrowFactory
    function beaconOf(uint32 groupId) external view returns (address beacon) {
        return _getStorage().beaconOf[groupId];
    }

    /// @inheritdoc IEscrowFactory
    function groupCount() external view returns (uint32 count) {
        return _getStorage().groupCount;
    }

    /// @inheritdoc IEscrowFactory
    function activeGroupId() external view returns (uint32 groupId) {
        return _getStorage().activeGroupId;
    }

    /// @inheritdoc IEscrowFactory
    function settlementHold() external view returns (uint32 hold) {
        return _getStorage().settlementHold;
    }

    /// @inheritdoc IEscrowFactory
    function feeBps() external view returns (uint16 fee) {
        return _getStorage().feeBps;
    }

    /// @inheritdoc IEscrowFactory
    function deliveryAssets(address asset) external view returns (AssetStandard standard) {
        return _getStorage().deliveryAssets[asset];
    }

    /// @inheritdoc IEscrowFactory
    function voucherStatus(bytes32 escrowId) external view returns (VoucherStatus status) {
        return _getStorage().voucherStatus[escrowId];
    }

    /// @inheritdoc IEscrowFactory
    function hashVoucher(Voucher calldata v) external view returns (bytes32 digest) {
        return _hashVoucher(v);
    }

    /// @notice EIP-712 digest of the seller's acceptance of deal `escrowId` with terms `termsCommitment` (D74).
    /// @param escrowId Deal id.
    /// @param termsCommitment HMAC commitment to the terms.
    /// @return digest Typed hash the seller's account signs.
    function hashSellerAcceptance(bytes32 escrowId, bytes32 termsCommitment) public view returns (bytes32 digest) {
        return _hashTypedDataV4(keccak256(abi.encode(SELLER_ACCEPTANCE_TYPEHASH, escrowId, termsCommitment)));
    }

    /// @inheritdoc IEscrowFactory
    function paused() public view override(PausableUpgradeable, IEscrowFactory) returns (bool isPaused) {
        return super.paused();
    }

    /// @inheritdoc IEscrowFactory
    function totalPausedDuration() external view returns (uint64 duration) {
        EscrowFactoryStorage storage $ = _getStorage();
        duration = $.accumulatedPause;
        if (paused()) duration += _now() - $.pausedAt;
    }

    /* ---------------------------------------------------------------- internal */

    function _checkVoucherUnused(VoucherStatus status, bytes32 escrowId) private pure {
        if (status == VoucherStatus.Used) revert VoucherAlreadyUsed(escrowId);
        if (status == VoucherStatus.Revoked) revert VoucherIsRevoked(escrowId);
    }

    /// @dev Parties, amounts, deadlines, group and delivery (C04–C10, C16).
    function _checkContent(EscrowFactoryStorage storage $, Voucher calldata v) private view {
        if (
            v.buyer == address(0) || v.seller == address(0) || v.arbiter == address(0) || v.buyer == v.seller
                || v.arbiter == v.buyer || v.arbiter == v.seller
        ) revert InvalidParties();
        if (!_isCentMultiple(v.paymentAmount)) revert InvalidAmount(v.paymentAmount);
        if (v.deadline <= v.voucherDeadline) revert InvalidDeadline(v.deadline);
        if (v.groupId != $.activeGroupId) revert GroupNotActive(v.groupId, $.activeGroupId);

        if (v.deliveryKind == CounterpartKind.OnChain) {
            AssetStandard allowedStandard = $.deliveryAssets[v.deliveryAsset];
            if (allowedStandard == AssetStandard.None || allowedStandard != v.deliveryStandard) {
                revert DeliveryAssetNotAllowed(v.deliveryAsset);
            }
            if (v.deliveryStandard == AssetStandard.ERC20 && v.deliveryAmountOrId == 0) {
                revert InvalidAmount(v.deliveryAmountOrId);
            }
        } else {
            if (v.deliveryStandard != AssetStandard.None || v.deliveryAsset != address(0)) {
                revert DeliveryAssetNotAllowed(v.deliveryAsset);
            }
            if (!_isCentMultiple(v.deliveryAmountOrId)) revert InvalidAmount(v.deliveryAmountOrId);
        }
    }

    /// @dev C11 (TERMS_APPROVER with zero delay, checked now) and C12 (seller acceptance, EOA or ERC-1271).
    function _checkSignatures(Voucher calldata v, bytes calldata approverSig, bytes calldata sellerSig) private view {
        // The third value is only the argument of the recovery error; the error kind alone decides.
        // slither-disable-next-line unused-return
        (address signer, ECDSA.RecoverError err,) = ECDSA.tryRecover(_hashVoucher(v), approverSig);
        if (err != ECDSA.RecoverError.NoError || !_hasRoleNow(Roles.TERMS_APPROVER, signer)) {
            revert InvalidApproverSignature();
        }
        if (!SignatureChecker.isValidSignatureNow(
                v.seller, hashSellerAcceptance(v.escrowId, v.termsCommitment), sellerSig
            )) {
            revert InvalidSellerSignature();
        }
    }

    /// @dev C13 (arbiter holds ARBITER with zero delay, D56) and C14 (both parties have KYC).
    function _checkArbiterAndKyc(Voucher calldata v) private view {
        if (!_hasRoleNow(Roles.ARBITER, v.arbiter)) revert ArbiterNotAuthorized(v.arbiter);
        if (!IDENTITY_REGISTRY.isVerified(v.buyer)) revert PartyNotVerified(v.buyer);
        if (!IDENTITY_REGISTRY.isVerified(v.seller)) revert PartyNotVerified(v.seller);
    }

    /// @dev True if `account` holds `roleId` with zero execution delay (D62).
    function _hasRoleNow(uint64 roleId, address account) private view returns (bool) {
        (bool isMember, uint32 executionDelay) = IAccessManager(authority()).hasRole(roleId, account);
        return isMember && executionDelay == 0;
    }

    /// @dev Every Voucher field is a static 32-byte word, so `abi.encode(v)` equals the EIP-712 `encodeData` (enums as
    /// uint8). Checked against an explicit field-by-field encoding and a fixed vector in the tests.
    function _hashVoucher(Voucher calldata v) private view returns (bytes32) {
        return _hashTypedDataV4(keccak256(bytes.concat(VOUCHER_TYPEHASH, abi.encode(v))));
    }

    function _predict(EscrowFactoryStorage storage $, bytes32 escrowId, uint32 groupId) private view returns (address) {
        // The "literal" Slither sees is the BeaconProxy creation code, not a hand-written number.
        // slither-disable-next-line too-many-digits
        bytes memory initCode = bytes.concat(type(BeaconProxy).creationCode, abi.encode($.beaconOf[groupId], bytes("")));
        return Create2.computeAddress(escrowId, keccak256(initCode));
    }

    /// @dev Emitted after Escrow.initialize, the only call that can run untrusted code (the receivable mint has no
    /// callback). createEscrow is nonReentrant and the voucher is already used, so the log order cannot be forged.
    function _emitCreated(Voucher calldata v, address escrow, uint16 feeSnapshot, uint32 holdSnapshot) private {
        // forge-lint: disable-start(reentrancy-events)
        emit EscrowCreated(
            v.escrowId,
            escrow,
            v.buyer,
            v.seller,
            v.arbiter,
            v.termsCommitment,
            feeSnapshot,
            v.deadline,
            v.groupId,
            holdSnapshot
        );
        // forge-lint: disable-end(reentrancy-events)
    }

    /// @dev PROP-36: the implementation must have code, be bound to this factory (`FACTORY()`) and expose a version
    /// (`VERSION() > 0`). The version check rejects the satellite implementations, which also expose `FACTORY()`.
    function _createGroup(address implementation) private returns (uint32 groupId) {
        if (implementation.code.length == 0) revert InvalidImplementation(implementation);
        try IEscrow(implementation).FACTORY() returns (address boundFactory) {
            if (boundFactory != address(this)) revert InvalidImplementation(implementation);
        } catch {
            revert InvalidImplementation(implementation);
        }
        try IEscrow(implementation).VERSION() returns (uint16 version) {
            if (version == 0) revert InvalidImplementation(implementation);
        } catch {
            revert InvalidImplementation(implementation);
        }

        EscrowFactoryStorage storage $ = _getStorage();
        groupId = ++$.groupCount;
        address beacon = address(new UpgradeableBeacon(implementation, TIMELOCK));
        $.beaconOf[groupId] = beacon;
        // The calls before the event are views of the implementation (STATICCALL) and the beacon creation, whose
        // constructor only stores the implementation and the owner; the caller is the Timelock or the initializer.
        // forge-lint: disable-next-line(reentrancy-events)
        emit GroupCreated(groupId, beacon, implementation);
    }

    // The setters below run inside `restricted` functions or `initialize`; the only call before their events is the
    // AccessManager check (governance contract), so the event order cannot be reordered.

    function _setActiveGroup(uint32 groupId) private {
        EscrowFactoryStorage storage $ = _getStorage();
        // forge-lint: disable-next-line(reentrancy-events)
        emit ActiveGroupChanged($.activeGroupId, groupId);
        $.activeGroupId = groupId;
    }

    function _setFeeBps(uint16 newFeeBps) private {
        if (newFeeBps > MAX_FEE_BPS) revert FeeAboveMax(newFeeBps);
        EscrowFactoryStorage storage $ = _getStorage();
        // forge-lint: disable-next-line(reentrancy-events)
        emit FeeUpdated($.feeBps, newFeeBps);
        $.feeBps = newFeeBps;
    }

    function _setSettlementHold(uint32 newHold) private {
        if (newHold < Constants.MIN_SETTLEMENT_HOLD || newHold > Constants.MAX_SETTLEMENT_HOLD) {
            revert InvalidSettlementHold(newHold);
        }
        EscrowFactoryStorage storage $ = _getStorage();
        // forge-lint: disable-next-line(reentrancy-events)
        emit SettlementHoldUpdated($.settlementHold, newHold);
        $.settlementHold = newHold;
    }

    /// @dev Reverts with EnforcedPause if already paused.
    function _pauseAndRecord() private {
        _getStorage().pausedAt = _now();
        _pause();
    }

    /// @dev Current time as uint64. The paused time is measured in hours or days, so validator timestamp drift
    /// (seconds, permissioned QBFT) does not matter.
    function _now() private view returns (uint64) {
        // Safe: block.timestamp fits in uint64 for the next ~584 billion years.
        // forge-lint: disable-next-line(unsafe-typecast)
        return uint64(block.timestamp); // forge-lint: disable-line(block-timestamp)
    }

    function _isCentMultiple(uint256 amount) private pure returns (bool) {
        return amount != 0 && amount % Constants.CENT == 0;
    }

    /// @dev Upgrades go through the AccessManager: by default `upgradeToAndCall` requires ADMIN_ROLE (the Timelock).
    function _authorizeUpgrade(address) internal override restricted {}

    function _getStorage() private pure returns (EscrowFactoryStorage storage $) {
        assembly {
            $.slot := STORAGE_LOCATION
        }
    }
}
