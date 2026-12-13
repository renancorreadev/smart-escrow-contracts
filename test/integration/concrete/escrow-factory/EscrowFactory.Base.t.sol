// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import {BrlToken} from "../../../../src/BrlToken.sol";
import {EscrowFactory} from "../../../../src/EscrowFactory.sol";
import {IdentityRegistry} from "../../../../src/IdentityRegistry.sol";
import {ReceivableNFT} from "../../../../src/ReceivableNFT.sol";
import {Constants} from "../../../../src/libraries/Constants.sol";
import {Roles} from "../../../../src/libraries/Roles.sol";
import {AssetStandard, CounterpartKind, Voucher} from "../../../../src/types/EscrowTypes.sol";
import {MockDeliveryNft, MockDeliveryToken} from "../../../mocks/MockDeliveryAssets.sol";
import {MockEscrowImplementation} from "../../../mocks/MockEscrowImplementation.sol";
import {BaseTest} from "../../../utils/BaseTest.sol";

/// @title EscrowFactory test base
/// @notice Deploys the topology the way the deployment will (deploy.md, n2 to n12): IdentityRegistry, ReceivableNFT and
/// BrlToken pointing at the PREDICTED factory proxy, a test Escrow implementation, and the factory itself. Binds the
/// factory functions to their roles (D96), grants the operational roles, gives KYC to the parties and lifts the
/// initial pause (D118) through the Timelock. Holds voucher and signature helpers and the BTT modifiers.
abstract contract EscrowFactory_Base_Test is BaseTest {
    IdentityRegistry internal registry;
    ReceivableNFT internal nft;
    BrlToken internal brl;
    MockEscrowImplementation internal escrowImplementation;
    EscrowFactory internal factoryImplementation;
    EscrowFactory internal escrowFactory;

    MockDeliveryToken internal deliveryToken;
    MockDeliveryNft internal deliveryNft;

    address internal termsApprover;
    uint256 internal termsApproverKey;
    uint256 internal sellerKey;

    function setUp() public virtual override {
        BaseTest.setUp();
        (termsApprover, termsApproverKey) = makeAddrAndKey("termsApprover");
        (, sellerKey) = makeAddrAndKey("seller");

        // n2..n12: every satellite receives the factory proxy address before it exists.
        uint64 nonce = vm.getNonce(address(this));
        address predictedFactory = vm.computeCreateAddress(address(this), nonce + 8);

        registry = IdentityRegistry(
            _proxy(
                address(new IdentityRegistry(predictedFactory)),
                abi.encodeCall(IdentityRegistry.initialize, (address(accessManager)))
            )
        );
        nft = ReceivableNFT(
            _proxy(
                address(new ReceivableNFT(predictedFactory, address(registry))),
                abi.encodeCall(ReceivableNFT.initialize, (address(accessManager)))
            )
        );
        brl = BrlToken(
            _proxy(
                address(new BrlToken(predictedFactory)), abi.encodeCall(BrlToken.initialize, (address(accessManager)))
            )
        );
        escrowImplementation = new MockEscrowImplementation(predictedFactory, address(nft), 1);
        factoryImplementation = new EscrowFactory(address(nft), address(registry), address(brl), timelock);
        escrowFactory = EscrowFactory(
            _proxy(
                address(factoryImplementation),
                abi.encodeCall(
                    EscrowFactory.initialize,
                    (
                        address(accessManager),
                        address(escrowImplementation),
                        Constants.DEFAULT_FEE_BPS,
                        Constants.DEFAULT_SETTLEMENT_HOLD
                    )
                )
            )
        );
        assertEq(address(escrowFactory), predictedFactory, "factory at the predicted address");
        vm.label(address(escrowFactory), "EscrowFactory");
        vm.label(address(registry), "IdentityRegistry");
        vm.label(address(nft), "ReceivableNFT");
        vm.label(address(brl), "BrlToken");

        // D96: function roles; the other restricted functions stay on ADMIN_ROLE (Timelock).
        _setFunctionRole(address(escrowFactory), EscrowFactory.revokeVoucher.selector, Roles.TERMS_APPROVER);
        _setFunctionRole(address(escrowFactory), EscrowFactory.pause.selector, Roles.PAUSER);
        _setFunctionRole(address(registry), IdentityRegistry.setKyc.selector, Roles.KYC_REGISTRAR);
        _setFunctionRole(address(registry), IdentityRegistry.revokeKyc.selector, Roles.KYC_REGISTRAR);
        _grantRole(Roles.TERMS_APPROVER, termsApprover);
        _grantRole(Roles.PAUSER, safe);
        _grantRole(Roles.ARBITER, arbiter);
        _grantRole(Roles.KYC_REGISTRAR, platformSigner);

        deliveryToken = new MockDeliveryToken();
        deliveryNft = new MockDeliveryNft();
        vm.startPrank(timelock);
        escrowFactory.setDeliveryAssetAllowed(address(deliveryToken), AssetStandard.ERC20, true);
        escrowFactory.setDeliveryAssetAllowed(address(deliveryNft), AssetStandard.ERC721, true);
        // D118: the factory is born paused; the Timelock lifts the pause after the deployment is verified. KYC can
        // only be registered after that, because setKyc is blocked by the global pause.
        escrowFactory.unpause();
        vm.stopPrank();
        _setKyc(buyer);
        _setKyc(seller);
    }

    /* ---------------------------------------------------------------- helpers */

    function _proxy(address implementation, bytes memory data) internal returns (address) {
        return address(new ERC1967Proxy(implementation, data));
    }

    function _setKyc(address account) internal {
        vm.prank(platformSigner);
        registry.setKyc(account, uint64(vm.getBlockTimestamp() + 365 days));
    }

    /// @dev A valid voucher with an off-chain delivery: R$ 5,000.00 for a delivery declared at R$ 5,000.00.
    function _voucher() internal view returns (Voucher memory v) {
        uint64 now_ = uint64(vm.getBlockTimestamp());
        v = Voucher({
            escrowId: keccak256("deal-1"),
            buyer: buyer,
            seller: seller,
            arbiter: arbiter,
            termsCommitment: keccak256("terms"),
            paymentAmount: _brl(5000),
            deliveryKind: CounterpartKind.OffChain,
            deliveryStandard: AssetStandard.None,
            deliveryAsset: address(0),
            deliveryAmountOrId: _brl(5000),
            deadline: now_ + 30 days,
            voucherDeadline: now_ + 1 days,
            groupId: 1
        });
    }

    function _sign(uint256 key, bytes32 digest) internal pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, digest);
        return abi.encodePacked(r, s, v);
    }

    function _approverSig(Voucher memory v) internal view returns (bytes memory) {
        return _sign(termsApproverKey, escrowFactory.hashVoucher(v));
    }

    function _sellerSig(Voucher memory v) internal view returns (bytes memory) {
        return _sign(sellerKey, escrowFactory.hashSellerAcceptance(v.escrowId, v.termsCommitment));
    }

    /// @dev Calls createEscrow as the buyer with valid signatures.
    function _create(Voucher memory v) internal returns (address) {
        bytes memory approverSig = _approverSig(v);
        bytes memory sellerSig = _sellerSig(v);
        vm.prank(v.buyer);
        return escrowFactory.createEscrow(v, approverSig, sellerSig);
    }

    /// @dev Expects `createEscrow` with valid signatures over `v` to revert with `revertData`.
    function _expectCreateRevert(Voucher memory v, bytes memory revertData) internal {
        bytes memory approverSig = _approverSig(v);
        bytes memory sellerSig = _sellerSig(v);
        vm.expectRevert(revertData);
        vm.prank(v.buyer);
        escrowFactory.createEscrow(v, approverSig, sellerSig);
    }

    /* ---------------------------------------------------------------- BTT modifiers */

    modifier givenSystemNotPaused() {
        _;
    }

    modifier whenCallerIsBuyer() {
        _;
    }

    modifier whenVoucherNotExpired() {
        _;
    }

    modifier givenVoucherUnused() {
        _;
    }

    modifier whenContentValid() {
        _;
    }

    modifier whenSignaturesValid() {
        _;
    }

    modifier whenArbiterAuthorized() {
        _;
    }

    modifier whenPartiesVerified() {
        _;
    }
}
