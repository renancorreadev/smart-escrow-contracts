// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IAccessManaged} from "@openzeppelin/contracts/access/manager/IAccessManaged.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {ERC1967Utils} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Utils.sol";
import {UpgradeableBeacon} from "@openzeppelin/contracts/proxy/beacon/UpgradeableBeacon.sol";
import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";

import {EscrowFactory} from "../../../src/EscrowFactory.sol";
import {IEscrowFactory} from "../../../src/interfaces/IEscrowFactory.sol";
import {Constants} from "../../../src/libraries/Constants.sol";
import {AssetStandard, CounterpartKind, Voucher, VoucherStatus} from "../../../src/types/EscrowTypes.sol";
import {EscrowFactory_Base_Test} from "../../integration/concrete/escrow-factory/EscrowFactory.Base.t.sol";
import {ReentrantERC1271Wallet} from "../../mocks/MockERC1271Wallet.sol";
import {MockEscrowImplementation} from "../../mocks/MockEscrowImplementation.sol";

/// @title EscrowFactory unit tests
/// @notice Deployment and initial configuration (D118), upgrade authorization, storage layout, the EIP-712 fixed vector
/// shared with the backend signer, reentrancy through ERC-1271, and fuzzing of addresses and amounts.
contract EscrowFactory_Unit_Test is EscrowFactory_Base_Test {
    bytes32 internal constant NAMESPACE_SLOT =
        keccak256(abi.encode(uint256(keccak256("smartescrow.storage.EscrowFactory")) - 1)) & ~bytes32(uint256(0xff));

    // EIP-712 fixed vector (docs/lld/eip712.md), computed independently with `cast`.
    bytes32 internal constant VECTOR_VOUCHER_TYPEHASH =
        0x611b61014f8bcd63eaa7921c4d31cbcf94b06312b7a2b30f5580c7f80a82bb11;
    bytes32 internal constant VECTOR_STRUCT_HASH = 0x81405ef73f12d73551e3df424dc0e8732871a01920fee370301a45a735ba7f06;
    bytes32 internal constant VECTOR_DOMAIN_SEPARATOR =
        0xe8c7881c6b1be7b55c8816218c52f1603f8e3bf1d3f4a170f111ad25ace3d990;
    bytes32 internal constant VECTOR_DIGEST = 0x76165cc6e8d553ebbc4f946292d2b52fdaf68eda32d1af06df1ecbf0e550263c;
    bytes32 internal constant VECTOR_SELLER_TYPEHASH =
        0xcee7c25290516211dc8f02be9255ea13d69c8df3f6350d268ccee9da98ce6d55;
    bytes32 internal constant VECTOR_SELLER_STRUCT_HASH =
        0xf02d76ee0a3761428489a266559aac38122c17997e4896abae3cc4e80942d94f;
    bytes32 internal constant VECTOR_SELLER_DIGEST = 0x955fc50d24902b7b73576177d31ef2064904e024aceb5fa3f7b59584a7084535;
    bytes32 internal constant DOMAIN_TYPEHASH =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");

    /* ---------------------------------------------------------------- deployment (deploy.md C04, C06) */

    function test_Constructor_SetsImmutables() external view {
        assertEq(escrowFactory.RECEIVABLE_NFT(), address(nft));
        assertEq(address(escrowFactory.IDENTITY_REGISTRY()), address(registry));
        assertEq(escrowFactory.BRL_TOKEN(), address(brl));
        assertEq(escrowFactory.TIMELOCK(), timelock);
        assertEq(escrowFactory.MAX_FEE_BPS(), Constants.MAX_FEE_BPS);
    }

    function test_RevertWhen_ConstructorAddressZero() external {
        vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.InvalidAccount.selector, address(0)));
        new EscrowFactory(address(0), address(registry), address(brl), timelock);
        vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.InvalidAccount.selector, address(0)));
        new EscrowFactory(address(nft), address(0), address(brl), timelock);
        vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.InvalidAccount.selector, address(0)));
        new EscrowFactory(address(nft), address(registry), address(0), timelock);
        vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.InvalidAccount.selector, address(0)));
        new EscrowFactory(address(nft), address(registry), address(brl), address(0));
    }

    /// @dev Traceability: test_Deploy_FactoryStartsPaused, test_Deploy_InitialConfig,
    /// test_Deploy_FirstGroupBeaconOwnedByTimelock (D118, D122, D65, D133).
    function test_Initialize_InitialConfigAndStartsPaused() external {
        EscrowFactory fresh = _freshFactory(Constants.DEFAULT_FEE_BPS, Constants.DEFAULT_SETTLEMENT_HOLD);
        assertTrue(fresh.paused(), "born paused");
        assertEq(fresh.feeBps(), 100);
        assertEq(fresh.settlementHold(), 5 days);
        assertEq(fresh.groupCount(), 1);
        assertEq(fresh.activeGroupId(), 1);
        UpgradeableBeacon beacon = UpgradeableBeacon(fresh.beaconOf(1));
        assertEq(beacon.owner(), timelock);
        assertEq(MockEscrowImplementation(beacon.implementation()).FACTORY(), address(fresh));
        assertEq(fresh.authority(), address(accessManager));
    }

    function test_RevertWhen_InitializeWithInvalidConfig() external {
        // Fee and hold are checked before the group is created, so the implementation binding does not matter here.
        vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.FeeAboveMax.selector, Constants.MAX_FEE_BPS + 1));
        new ERC1967Proxy(
            address(factoryImplementation),
            abi.encodeCall(
                EscrowFactory.initialize,
                (address(accessManager), address(escrowImplementation), Constants.MAX_FEE_BPS + 1, 5 days)
            )
        );
        vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.InvalidSettlementHold.selector, 0));
        new ERC1967Proxy(
            address(factoryImplementation),
            abi.encodeCall(EscrowFactory.initialize, (address(accessManager), address(escrowImplementation), 100, 0))
        );
        vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.InvalidAccount.selector, address(0)));
        new ERC1967Proxy(
            address(factoryImplementation),
            abi.encodeCall(EscrowFactory.initialize, (address(0), address(escrowImplementation), 100, 5 days))
        );
    }

    /// @dev ADR 0002, T25: nobody can take over the implementation by initializing it.
    function test_RevertWhen_InitializeOnImplementation() external {
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        factoryImplementation.initialize(address(accessManager), address(escrowImplementation), 100, 5 days);
    }

    function test_RevertWhen_InitializeTwice() external {
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        escrowFactory.initialize(stranger, address(escrowImplementation), 100, 5 days);
    }

    /* ---------------------------------------------------------------- upgrade */

    function test_UpgradeToAndCall_ByTimelockKeepsState() external {
        address deal = _create(_voucher());
        EscrowFactory newImplementation = new EscrowFactory(address(nft), address(registry), address(brl), timelock);
        vm.prank(timelock);
        escrowFactory.upgradeToAndCall(address(newImplementation), "");

        assertEq(
            vm.load(address(escrowFactory), ERC1967Utils.IMPLEMENTATION_SLOT), _toBytes32(address(newImplementation))
        );
        assertTrue(escrowFactory.isEscrow(deal), "registry survives the upgrade");
        assertEq(uint8(escrowFactory.voucherStatus(keccak256("deal-1"))), uint8(VoucherStatus.Used));
        assertEq(escrowFactory.hashVoucher(_voucher()), _expectedDigest(_voucher()), "EIP-712 domain survives");
    }

    function test_RevertWhen_UpgradeByPauserOrApprover() external {
        EscrowFactory newImplementation = new EscrowFactory(address(nft), address(registry), address(brl), timelock);
        address[2] memory callers = [safe, termsApprover];
        for (uint256 i; i < callers.length; ++i) {
            vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, callers[i]));
            vm.prank(callers[i]);
            escrowFactory.upgradeToAndCall(address(newImplementation), "");
        }
    }

    /* ---------------------------------------------------------------- storage (ERC-7201) */

    /// @dev Field offsets: beaconOf 0, groupCount/activeGroupId/feeBps/settlementHold packed in 1, deliveryAssets 2,
    /// groupOf 3, voucherStatus 4, pausedAt/accumulatedPause packed in 5.
    function test_Storage_UsesErc7201Namespace() external {
        address deal = _create(_voucher());
        uint256 base = uint256(NAMESPACE_SLOT);

        assertEq(
            vm.load(address(escrowFactory), keccak256(abi.encode(uint256(1), base))),
            _toBytes32(escrowFactory.beaconOf(1)),
            "beaconOf[1]"
        );
        uint256 packed = uint256(vm.load(address(escrowFactory), bytes32(base + 1)));
        assertEq(uint32(packed), 1, "groupCount");
        assertEq(uint32(packed >> 32), 1, "activeGroupId");
        assertEq(uint16(packed >> 64), Constants.DEFAULT_FEE_BPS, "feeBps");
        assertEq(uint32(packed >> 80), Constants.DEFAULT_SETTLEMENT_HOLD, "settlementHold");
        assertEq(uint256(vm.load(address(escrowFactory), keccak256(abi.encode(deal, base + 3)))), 1, "groupOf[deal]");
        assertEq(
            uint256(vm.load(address(escrowFactory), keccak256(abi.encode(keccak256("deal-1"), base + 4)))),
            uint256(VoucherStatus.Used),
            "voucherStatus"
        );
    }

    /* ---------------------------------------------------------------- EIP-712 (fixed vector) */

    /// @dev The vector itself, recomputed in Solidity with the fixed domain (chainId 1337, verifyingContract 0x40..04).
    function test_Eip712_FixedVector() external pure {
        assertEq(
            keccak256(
                "Voucher(bytes32 escrowId,address buyer,address seller,address arbiter,bytes32 termsCommitment,"
                "uint256 paymentAmount,uint8 deliveryKind,uint8 deliveryStandard,address deliveryAsset,"
                "uint256 deliveryAmountOrId,uint64 deadline,uint64 voucherDeadline,uint32 groupId)"
            ),
            VECTOR_VOUCHER_TYPEHASH
        );
        assertEq(_explicitStructHash(_vectorVoucher()), VECTOR_STRUCT_HASH);
        bytes32 domain = keccak256(
            abi.encode(
                DOMAIN_TYPEHASH,
                keccak256("SmartEscrowFactory"),
                keccak256("1"),
                uint256(1337),
                address(0x4000000000000000000000000000000000000004)
            )
        );
        assertEq(domain, VECTOR_DOMAIN_SEPARATOR);
        assertEq(keccak256(abi.encodePacked("\x19\x01", domain, VECTOR_STRUCT_HASH)), VECTOR_DIGEST);
        assertEq(
            keccak256(abi.encode(VECTOR_SELLER_TYPEHASH, bytes32(uint256(type(uint256).max / 15)), _vectorTerms())),
            VECTOR_SELLER_STRUCT_HASH
        );
        assertEq(keccak256(abi.encodePacked("\x19\x01", domain, VECTOR_SELLER_STRUCT_HASH)), VECTOR_SELLER_DIGEST);
    }

    /// @dev The contract produces the vector: same type hashes, same struct hash, and the standard domain built from
    /// its own name, version, chain and address.
    function test_Eip712_ContractMatchesVector() external view {
        assertEq(escrowFactory.VOUCHER_TYPEHASH(), VECTOR_VOUCHER_TYPEHASH);
        assertEq(escrowFactory.SELLER_ACCEPTANCE_TYPEHASH(), VECTOR_SELLER_TYPEHASH);
        (, string memory name, string memory version, uint256 chainId, address verifyingContract,,) =
            escrowFactory.eip712Domain();
        assertEq(name, Constants.EIP712_NAME);
        assertEq(version, Constants.EIP712_VERSION);
        assertEq(chainId, block.chainid);
        assertEq(verifyingContract, address(escrowFactory));

        bytes32 domain = _domainSeparator();
        assertEq(
            escrowFactory.hashVoucher(_vectorVoucher()),
            keccak256(abi.encodePacked("\x19\x01", domain, VECTOR_STRUCT_HASH))
        );
        assertEq(
            escrowFactory.hashSellerAcceptance(bytes32(uint256(type(uint256).max / 15)), _vectorTerms()),
            keccak256(abi.encodePacked("\x19\x01", domain, VECTOR_SELLER_STRUCT_HASH))
        );
    }

    /// @dev Traceability: test_RevertWhen_VoucherReplayedOnOtherChain. The same signatures on another chain recover
    /// another signer, because the domain includes the chain id.
    function test_RevertWhen_VoucherReplayedOnOtherChain() external {
        Voucher memory v = _voucher();
        bytes memory approverSig = _approverSig(v);
        bytes memory sellerSig = _sellerSig(v);
        vm.chainId(block.chainid + 1);
        vm.expectRevert(IEscrowFactory.InvalidApproverSignature.selector);
        vm.prank(buyer);
        escrowFactory.createEscrow(v, approverSig, sellerSig);
    }

    /// @dev The same signatures on another factory (another verifying contract) do not work either.
    function test_RevertWhen_VoucherReplayedOnOtherFactory() external {
        Voucher memory v = _voucher();
        EscrowFactory other = _freshFactory(Constants.DEFAULT_FEE_BPS, Constants.DEFAULT_SETTLEMENT_HOLD);
        assertTrue(other.hashVoucher(v) != escrowFactory.hashVoucher(v));
    }

    /// @dev ECDSA malleability: the high-s twin of a valid signature is rejected.
    function test_RevertWhen_ApproverSignatureHighS() external {
        Voucher memory v = _voucher();
        (uint8 recId, bytes32 r, bytes32 s) = vm.sign(termsApproverKey, escrowFactory.hashVoucher(v));
        uint256 n = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
        bytes memory highS = abi.encodePacked(r, bytes32(n - uint256(s)), recId == 27 ? uint8(28) : uint8(27));
        bytes memory sellerSig = _sellerSig(v);
        vm.expectRevert(IEscrowFactory.InvalidApproverSignature.selector);
        vm.prank(buyer);
        escrowFactory.createEscrow(v, highS, sellerSig);
    }

    /* ---------------------------------------------------------------- reentrancy */

    /// @dev The seller's account is called with STATICCALL: a reentrant createEscrow from isValidSignature fails, the
    /// wallet sees the failure, and the outer creation completes once.
    function test_Reentrancy_SellerAccountCannotReenter() external {
        ReentrantERC1271Wallet wallet = new ReentrantERC1271Wallet();
        _setKyc(address(wallet));
        Voucher memory v = _voucher();
        v.seller = address(wallet);
        bytes memory approverSig = _approverSig(v);

        Voucher memory other = _voucher();
        other.escrowId = keccak256("deal-reentrant");
        wallet.setReentry(address(escrowFactory), abi.encodeCall(EscrowFactory.revokeVoucher, (other.escrowId)));

        vm.prank(buyer);
        address deal = escrowFactory.createEscrow(v, approverSig, "");
        assertTrue(escrowFactory.isEscrow(deal));
        assertEq(uint8(escrowFactory.voucherStatus(other.escrowId)), uint8(VoucherStatus.Unused));
    }

    /* ---------------------------------------------------------------- views */

    function test_RevertWhen_PredictUnknownGroup() external {
        vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.UnknownGroup.selector, 9));
        escrowFactory.predictEscrowAddress(keccak256("deal-1"), 9);
    }

    function test_IsEscrow_FalseForUnknown() external view {
        assertFalse(escrowFactory.isEscrow(stranger));
        assertEq(escrowFactory.groupOf(stranger), 0);
        assertEq(escrowFactory.beaconOf(9), address(0));
    }

    /* ---------------------------------------------------------------- boundaries and fuzz */

    /// @dev D90 boundary: exactly one cent is accepted.
    function test_CreateEscrow_PaymentOfOneCent() external {
        Voucher memory v = _voucher();
        v.paymentAmount = Constants.CENT;
        v.deliveryAmountOrId = Constants.CENT;
        assertTrue(escrowFactory.isEscrow(_create(v)));
    }

    /// @dev Traceability: testFuzz_CreateEscrow_AddressMatchesPredictionPerGroup. Any escrowId lands on the predicted
    /// address of the active group, and the same id predicts a different address in another group.
    function testFuzz_CreateEscrow_AddressMatchesPredictionPerGroup(bytes32 escrowId, bool useSecondGroup) external {
        uint32 groupId = 1;
        if (useSecondGroup) {
            vm.startPrank(timelock);
            escrowFactory.createGroup(address(escrowImplementation));
            escrowFactory.setActiveGroup(2);
            vm.stopPrank();
            groupId = 2;
            assertTrue(
                escrowFactory.predictEscrowAddress(escrowId, 1) != escrowFactory.predictEscrowAddress(escrowId, 2)
            );
        }
        Voucher memory v = _voucher();
        v.escrowId = escrowId;
        v.groupId = groupId;
        address predicted = escrowFactory.predictEscrowAddress(escrowId, groupId);
        assertEq(_create(v), predicted);
        assertEq(escrowFactory.groupOf(predicted), groupId);
    }

    /// @dev Any payment is accepted if and only if it is a positive multiple of CENT (D90).
    function testFuzz_CreateEscrow_PaymentAmountRule(uint256 amount) external {
        amount = bound(amount, 0, 1e18);
        Voucher memory v = _voucher();
        v.paymentAmount = amount;
        if (amount == 0 || amount % Constants.CENT != 0) {
            _expectCreateRevert(v, abi.encodeWithSelector(IEscrowFactory.InvalidAmount.selector, amount));
        } else {
            assertTrue(escrowFactory.isEscrow(_create(v)));
        }
    }

    /// @dev `abi.encode(v)` (used by the contract) equals the explicit EIP-712 encodeData for any voucher.
    function testFuzz_HashVoucher_MatchesExplicitEncoding(Voucher memory v) external view {
        v.deliveryKind = CounterpartKind(bound(uint8(v.deliveryKind), 0, 1));
        v.deliveryStandard = AssetStandard(bound(uint8(v.deliveryStandard), 0, 2));
        assertEq(
            escrowFactory.hashVoucher(v),
            keccak256(abi.encodePacked("\x19\x01", _domainSeparator(), _explicitStructHash(v)))
        );
    }

    /* ---------------------------------------------------------------- helpers */

    /// @dev A second factory proxy with its own Escrow implementation bound to it (PROP-36): the implementation is
    /// created first, pointing at the predicted proxy address.
    function _freshFactory(uint16 fee, uint32 hold) private returns (EscrowFactory) {
        address predicted = vm.computeCreateAddress(address(this), vm.getNonce(address(this)) + 1);
        MockEscrowImplementation boundImplementation = new MockEscrowImplementation(predicted, address(nft), 1);
        return EscrowFactory(
            address(
                new ERC1967Proxy(
                    address(factoryImplementation),
                    abi.encodeCall(
                        EscrowFactory.initialize, (address(accessManager), address(boundImplementation), fee, hold)
                    )
                )
            )
        );
    }

    function _domainSeparator() private view returns (bytes32) {
        return keccak256(
            abi.encode(
                DOMAIN_TYPEHASH,
                keccak256(bytes(Constants.EIP712_NAME)),
                keccak256(bytes(Constants.EIP712_VERSION)),
                block.chainid,
                address(escrowFactory)
            )
        );
    }

    function _expectedDigest(Voucher memory v) private view returns (bytes32) {
        return keccak256(abi.encodePacked("\x19\x01", _domainSeparator(), _explicitStructHash(v)));
    }

    /// @dev Field-by-field EIP-712 encodeData, split in two abi.encode calls to stay within the stack.
    function _explicitStructHash(Voucher memory v) private pure returns (bytes32) {
        bytes memory head = abi.encode(
            VECTOR_VOUCHER_TYPEHASH,
            v.escrowId,
            v.buyer,
            v.seller,
            v.arbiter,
            v.termsCommitment,
            v.paymentAmount,
            uint8(v.deliveryKind)
        );
        bytes memory tail = abi.encode(
            uint8(v.deliveryStandard), v.deliveryAsset, v.deliveryAmountOrId, v.deadline, v.voucherDeadline, v.groupId
        );
        return keccak256(bytes.concat(head, tail));
    }

    function _vectorTerms() private pure returns (bytes32) {
        return 0x2222222222222222222222222222222222222222222222222222222222222222;
    }

    function _vectorVoucher() private pure returns (Voucher memory) {
        return Voucher({
            escrowId: 0x1111111111111111111111111111111111111111111111111111111111111111,
            buyer: 0x1000000000000000000000000000000000000001,
            seller: 0x2000000000000000000000000000000000000002,
            arbiter: 0x3000000000000000000000000000000000000003,
            termsCommitment: _vectorTerms(),
            paymentAmount: 5_000_000_000,
            deliveryKind: CounterpartKind.OffChain,
            deliveryStandard: AssetStandard.None,
            deliveryAsset: address(0),
            deliveryAmountOrId: 5_000_000_000,
            deadline: 1_800_000_000,
            voucherDeadline: 1_790_000_000,
            groupId: 1
        });
    }

    function _toBytes32(address account) private pure returns (bytes32) {
        return bytes32(uint256(uint160(account)));
    }
}
