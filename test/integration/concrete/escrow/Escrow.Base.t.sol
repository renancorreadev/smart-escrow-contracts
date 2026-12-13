// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Escrow} from "../../../../src/Escrow.sol";
import {Constants} from "../../../../src/libraries/Constants.sol";
import {Roles} from "../../../../src/libraries/Roles.sol";
import {AssetStandard, Counterpart, CounterpartKind, Voucher} from "../../../../src/types/EscrowTypes.sol";
import {EscrowFactory_Base_Test} from "../escrow-factory/EscrowFactory.Base.t.sol";

/// @title Escrow test base
/// @notice On top of the factory topology: the real Escrow implementation in group 2 (made active, D122), one address
/// per operational role (D39), and helpers that create a deal and drive it to each state through the real factory,
/// BrlToken, ReceivableNFT and IdentityRegistry.
abstract contract Escrow_Base_Test is EscrowFactory_Base_Test {
    Escrow internal escrowImpl;

    address internal brlMinter;
    address internal attestor;
    address internal settler;
    address internal paymentReverser;

    bytes32 internal constant PIX_REF = keccak256("pix-ref");
    bytes32 internal constant EVIDENCE = keccak256("evidence");
    bytes32 internal constant REASON = keccak256("reason");
    bytes32 internal constant REVERSAL = keccak256("med-order");
    uint256 internal constant NFT_ID = 7;

    function setUp() public virtual override {
        EscrowFactory_Base_Test.setUp();
        brlMinter = makeAddr("brlMinter");
        attestor = makeAddr("attestor");
        settler = makeAddr("settler");
        paymentReverser = makeAddr("paymentReverser");
        _grantRole(Roles.BRL_MINTER, brlMinter);
        _grantRole(Roles.ATTESTOR, attestor);
        _grantRole(Roles.SETTLER, settler);
        _grantRole(Roles.PAYMENT_REVERSER, paymentReverser);

        escrowImpl = new Escrow(
            address(escrowFactory), address(accessManager), address(brl), address(nft), address(registry), timelock
        );
        vm.label(address(escrowImpl), "EscrowImplementation");
        vm.startPrank(timelock);
        escrowFactory.createGroup(address(escrowImpl));
        escrowFactory.setActiveGroup(2);
        vm.stopPrank();

        deliveryToken.mint(seller, 1000e18);
        deliveryNft.mint(seller, NFT_ID);
    }

    /* ---------------------------------------------------------------- deal builders */

    /// @dev Off-chain delivery deal (default voucher) in the real Escrow group.
    function _offChainVoucher() internal view returns (Voucher memory v) {
        v = _voucher();
        v.groupId = 2;
    }

    function _erc20Voucher() internal view returns (Voucher memory v) {
        v = _offChainVoucher();
        v.deliveryKind = CounterpartKind.OnChain;
        v.deliveryStandard = AssetStandard.ERC20;
        v.deliveryAsset = address(deliveryToken);
        v.deliveryAmountOrId = 100e18;
    }

    function _erc721Voucher() internal view returns (Voucher memory v) {
        v = _offChainVoucher();
        v.deliveryKind = CounterpartKind.OnChain;
        v.deliveryStandard = AssetStandard.ERC721;
        v.deliveryAsset = address(deliveryNft);
        v.deliveryAmountOrId = NFT_ID;
    }

    function _createDeal(Voucher memory v) internal returns (Escrow) {
        return Escrow(_create(v));
    }

    function _fund(Escrow escrow) internal {
        vm.prank(brlMinter);
        escrow.fundPayment(PIX_REF);
    }

    function _attest(Escrow escrow) internal {
        uint256 declared = escrow.delivery().amountOrId;
        vm.prank(attestor);
        escrow.attest(EVIDENCE, declared);
    }

    /// @dev The seller approves and deposits the on-chain delivery (one UserOperation in production).
    function _deposit(Escrow escrow) internal {
        Counterpart memory d = escrow.delivery();
        vm.startPrank(seller);
        if (d.standard == AssetStandard.ERC20) {
            deliveryToken.approve(address(escrow), d.amountOrId);
        } else {
            deliveryNft.approve(address(escrow), d.amountOrId);
        }
        escrow.depositDelivery();
        vm.stopPrank();
    }

    /// @dev Off-chain deal, funded and attested: Ready, with the settlement hold running.
    function _readyOffChainDeal() internal returns (Escrow escrow) {
        escrow = _createDeal(_offChainVoucher());
        _fund(escrow);
        _attest(escrow);
    }

    /// @dev `by` (buyer or seller) opens a dispute.
    function _openDispute(Escrow escrow, address by) internal {
        vm.prank(by);
        escrow.openDispute(REASON);
    }

    /// @dev Creates a deal from `v` with a distinct id.
    function _createWithId(Voucher memory v, string memory id) internal returns (Escrow) {
        v.escrowId = keccak256(bytes(id));
        return _createDeal(v);
    }

    /// @dev Moves the clock to the end of the settlement hold of `escrow`.
    function _passHold(Escrow escrow) internal {
        vm.warp(escrow.settlementReleaseAt());
    }

    function _fee(uint256 amount, uint16 bps) internal pure returns (uint256) {
        return (amount * bps / Constants.BPS_DENOMINATOR) / Constants.CENT * Constants.CENT;
    }

    /* ---------------------------------------------------------------- BTT modifiers */

    modifier whenCallerHasRole() {
        _;
    }

    modifier givenStateActive() {
        _;
    }

    modifier whenBeforeDeadline() {
        _;
    }

    modifier givenCounterpartPending() {
        _;
    }

    modifier givenStateReady() {
        _;
    }

    modifier givenHoldOver() {
        _;
    }

    modifier whenCallerAllowed() {
        _;
    }
}
