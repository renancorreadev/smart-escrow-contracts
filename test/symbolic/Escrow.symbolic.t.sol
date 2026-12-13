// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {AccessManager} from "@openzeppelin/contracts/access/manager/AccessManager.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {BeaconProxy} from "@openzeppelin/contracts/proxy/beacon/BeaconProxy.sol";
import {UpgradeableBeacon} from "@openzeppelin/contracts/proxy/beacon/UpgradeableBeacon.sol";
import {Test} from "forge-std/Test.sol";

import {BrlToken} from "../../src/BrlToken.sol";
import {Escrow} from "../../src/Escrow.sol";
import {ReceivableNFT} from "../../src/ReceivableNFT.sol";
import {Roles} from "../../src/libraries/Roles.sol";
import {AssetStandard, CounterpartKind, State, Voucher} from "../../src/types/EscrowTypes.sol";
import {MockEscrowFactory} from "../mocks/MockEscrowFactory.sol";
import {MockIdentityRegistry} from "../mocks/MockIdentityRegistry.sol";

/// @title Escrow symbolic properties (Halmos)
/// @notice The real Escrow, BrlToken and ReceivableNFT; the factory (registry and pause) and the KYC registry are
/// mocks whose state is set by the test. Properties hold for every time, caller and pause state:
/// - the refund after the deadline always works, even while paused (D55, I-C13);
/// - settle succeeds exactly when the settlement hold is over (D133, I-C17);
/// - a settled deal is never reversed (D135, I-C18).
contract Escrow_Symbolic_Test is Test {
    address internal constant BUYER = address(0xB0B);
    address internal constant SELLER = address(0x5E11);
    address internal constant ARBITER = address(0xA4B);
    address internal constant MINTER = address(0x1111);
    address internal constant ATTESTOR = address(0x2222);
    address internal constant REVERSER = address(0x3333);
    address internal constant TIMELOCK = address(0x7111);
    uint64 internal constant START = 1_800_000_000;
    uint256 internal constant AMOUNT = 5000e6;

    MockEscrowFactory internal factory;
    MockIdentityRegistry internal registry;
    BrlToken internal brl;
    ReceivableNFT internal nft;
    Escrow internal escrow;

    function setUp() public {
        vm.warp(START);
        factory = new MockEscrowFactory();
        registry = new MockIdentityRegistry();
        AccessManager manager = new AccessManager(address(this));
        brl = BrlToken(
            address(
                new ERC1967Proxy(
                    address(new BrlToken(address(factory))), abi.encodeCall(BrlToken.initialize, (address(manager)))
                )
            )
        );
        nft = ReceivableNFT(
            address(
                new ERC1967Proxy(
                    address(new ReceivableNFT(address(factory), address(registry))),
                    abi.encodeCall(ReceivableNFT.initialize, (address(manager)))
                )
            )
        );
        Escrow implementation =
            new Escrow(address(factory), address(manager), address(brl), address(nft), address(registry), TIMELOCK);
        // As in production: a BeaconProxy created without init data, initialized by the factory (ERC1967Proxy refuses
        // empty init data in OpenZeppelin 5.7).
        UpgradeableBeacon beacon = new UpgradeableBeacon(address(implementation), TIMELOCK);
        escrow = Escrow(address(new BeaconProxy(address(beacon), "")));
        factory.setEscrow(address(escrow), true);
        registry.setVerified(SELLER, true);

        manager.grantRole(Roles.BRL_MINTER, MINTER, 0);
        manager.grantRole(Roles.ATTESTOR, ATTESTOR, 0);
        manager.grantRole(Roles.PAYMENT_REVERSER, REVERSER, 0);

        Voucher memory v = Voucher({
            escrowId: keccak256("deal-1"),
            buyer: BUYER,
            seller: SELLER,
            arbiter: ARBITER,
            termsCommitment: keccak256("terms"),
            paymentAmount: AMOUNT,
            deliveryKind: CounterpartKind.OffChain,
            deliveryStandard: AssetStandard.None,
            deliveryAsset: address(0),
            deliveryAmountOrId: AMOUNT,
            deadline: START + 30 days,
            voucherDeadline: START + 1 days,
            groupId: 1
        });
        vm.prank(address(factory));
        escrow.initialize(v, 100, 5 days);
    }

    /// @dev After the deadline, any caller refunds an Active deal, funded or not, paused or not; all BRL is burned.
    function check_RefundAfterDeadlineAlwaysWorks(bool funded, bool paused, uint64 when, address caller) external {
        if (funded) {
            vm.prank(MINTER);
            escrow.fundPayment(keccak256("pix"));
        }
        vm.assume(when >= escrow.deadline());
        vm.warp(when);
        factory.setPaused(paused);

        vm.prank(caller);
        (bool ok,) = address(escrow).call(abi.encodeCall(escrow.refund, ()));
        assert(ok);
        assert(escrow.state() == State.Refunded);
        assert(brl.totalSupply() == 0);
    }

    /// @dev A Ready deal settles exactly when the hold is over; once settled, nothing is left in BRL.
    function check_SettleExactlyAfterTheHold(uint64 when) external {
        _ready();
        uint64 releaseAt = escrow.settlementReleaseAt();
        vm.assume(when >= START);
        vm.warp(when);

        vm.prank(BUYER);
        (bool ok,) = address(escrow).call(abi.encodeCall(escrow.settle, ()));
        assert(ok == (when >= releaseAt));
        if (ok) {
            assert(escrow.state() == State.Settled);
            assert(brl.totalSupply() == 0);
        } else {
            assert(escrow.state() == State.Ready);
        }
    }

    /// @dev Whatever the holder's KYC (Settled or PaymentHeld), a settled deal cannot be reversed.
    function check_SettledDealIsNeverReversed(bool holderVerified, bytes32 commitment) external {
        _ready();
        vm.warp(escrow.settlementReleaseAt());
        registry.setVerified(SELLER, holderVerified);
        vm.prank(BUYER);
        escrow.settle();

        vm.prank(REVERSER);
        (bool ok,) = address(escrow).call(abi.encodeCall(escrow.reversePayment, (commitment)));
        assert(!ok);
        assert(escrow.state() == (holderVerified ? State.Settled : State.PaymentHeld));
    }

    function _ready() private {
        vm.prank(MINTER);
        escrow.fundPayment(keccak256("pix"));
        vm.prank(ATTESTOR);
        escrow.attest(keccak256("evidence"), AMOUNT);
    }
}
