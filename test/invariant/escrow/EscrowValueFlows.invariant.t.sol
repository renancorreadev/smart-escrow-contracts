// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";

import {BrlToken} from "../../../src/BrlToken.sol";
import {Escrow} from "../../../src/Escrow.sol";
import {IdentityRegistry} from "../../../src/IdentityRegistry.sol";
import {CounterpartKind, State, Voucher} from "../../../src/types/EscrowTypes.sol";
import {Escrow_Base_Test} from "../../integration/concrete/escrow/Escrow.Base.t.sol";
import {MockDeliveryToken} from "../../mocks/MockDeliveryAssets.sol";

/// @title Handler for the Escrow value-flow invariants
/// @notice Drives a fixed set of deals (off-chain and ERC-20 deliveries) through fund, attest, deposit, settle and
/// release, in random order and at random times, while toggling the seller's KYC. Records every settlement that
/// happened before the end of the hold and every state that went backwards.
contract EscrowValueFlowsHandler is Test {
    Escrow[] public deals;
    address internal immutable MINTER;
    address internal immutable ATTESTOR;
    address internal immutable SELLER;
    address internal immutable BUYER;
    address internal immutable KYC_REGISTRAR;
    IdentityRegistry internal immutable REGISTRY;
    MockDeliveryToken internal immutable TOKEN;

    mapping(Escrow escrow => uint8 rank) public ghostRank;
    bool public ghostSettledDuringHold;
    bool public ghostStateWentBack;

    constructor(
        Escrow[] memory deals_,
        address minter,
        address attestor,
        address seller,
        address buyer,
        address kycRegistrar,
        IdentityRegistry registry,
        MockDeliveryToken token
    ) {
        deals = deals_;
        MINTER = minter;
        ATTESTOR = attestor;
        SELLER = seller;
        BUYER = buyer;
        KYC_REGISTRAR = kycRegistrar;
        REGISTRY = registry;
        TOKEN = token;
    }

    function fund(uint256 index) external {
        Escrow escrow = _deal(index);
        vm.prank(MINTER);
        try escrow.fundPayment(keccak256("pix")) {} catch {}
        _track(escrow);
    }

    function fulfilDelivery(uint256 index) external {
        Escrow escrow = _deal(index);
        if (escrow.delivery().kind == CounterpartKind.OffChain) {
            uint256 declared = escrow.delivery().amountOrId;
            vm.prank(ATTESTOR);
            try escrow.attest(keccak256("evidence"), declared) {} catch {}
        } else {
            uint256 amount = escrow.delivery().amountOrId;
            vm.prank(SELLER);
            TOKEN.approve(address(escrow), amount);
            vm.prank(SELLER);
            try escrow.depositDelivery() {} catch {}
        }
        _track(escrow);
    }

    function settle(uint256 index) external {
        Escrow escrow = _deal(index);
        uint64 releaseAt = escrow.settlementReleaseAt();
        vm.prank(BUYER);
        try escrow.settle() {
            if (block.timestamp < releaseAt) ghostSettledDuringHold = true;
        } catch {}
        _track(escrow);
    }

    function release(uint256 index) external {
        Escrow escrow = _deal(index);
        try escrow.releaseHeldPayment() {} catch {}
        _track(escrow);
    }

    function toggleSellerKyc(bool verified) external {
        vm.prank(KYC_REGISTRAR);
        if (verified) {
            REGISTRY.setKyc(SELLER, uint64(block.timestamp + 365 days));
        } else {
            REGISTRY.revokeKyc(SELLER);
        }
    }

    function advanceTime(uint256 seconds_) external {
        vm.warp(block.timestamp + bound(seconds_, 1, 3 days));
    }

    function dealCount() external view returns (uint256) {
        return deals.length;
    }

    function _deal(uint256 index) private view returns (Escrow) {
        return deals[bound(index, 0, deals.length - 1)];
    }

    /// @dev Rank: Active 0, Ready 1, PaymentHeld 2, Settled 3. It may only grow.
    function _track(Escrow escrow) private {
        State s = escrow.state();
        uint8 rank = s == State.Active ? 0 : s == State.Ready ? 1 : s == State.PaymentHeld ? 2 : 3;
        if (rank < ghostRank[escrow]) ghostStateWentBack = true;
        ghostRank[escrow] = rank;
    }
}

/// @title Escrow value-flow invariants (I-C1, I-C2, I-C14, I-C16, I-C17)
contract EscrowValueFlows_Invariant_Test is Escrow_Base_Test {
    EscrowValueFlowsHandler internal handler;

    function setUp() public override {
        Escrow_Base_Test.setUp();
        Escrow[] memory deals = new Escrow[](4);
        for (uint256 i; i < 4; ++i) {
            bytes32 id = keccak256(abi.encode("deal", i));
            deals[i] = i % 2 == 0 ? _createWithId(_offChainVoucher(), id) : _createWithId(_erc20Voucher(), id);
        }
        handler = new EscrowValueFlowsHandler(
            deals, brlMinter, attestor, seller, buyer, platformSigner, registry, deliveryToken
        );
        targetContract(address(handler));
    }

    /// @dev I-C16 and friends: the BRL each deal holds matches its state.
    function invariant_BrlBalanceMatchesState() external view {
        uint256 n = handler.dealCount();
        for (uint256 i; i < n; ++i) {
            Escrow escrow = handler.deals(i);
            uint256 balance = BrlToken(address(brl)).balanceOf(address(escrow));
            State s = escrow.state();
            if (s == State.Settled) {
                assertEq(balance, 0, "Settled holds no BRL");
            } else if (s == State.PaymentHeld) {
                assertEq(balance, escrow.heldNetAmount(), "PaymentHeld holds exactly the net");
            } else {
                assertEq(balance, escrow.payment().fulfilled ? escrow.payment().amountOrId : 0, "open deal");
            }
        }
    }

    /// @dev I-C14: every BRL in existence sits in a deal.
    function invariant_SupplyEqualsDealBalances() external view {
        uint256 sum;
        uint256 n = handler.dealCount();
        for (uint256 i; i < n; ++i) {
            sum += brl.balanceOf(address(handler.deals(i)));
        }
        assertEq(brl.totalSupply(), sum);
    }

    /// @dev I-C1: an on-chain delivery is in the escrow exactly while deposited and not yet settled; then the buyer has it.
    function invariant_DeliveryCustody() external view {
        uint256 n = handler.dealCount();
        uint256 toBuyer;
        for (uint256 i; i < n; ++i) {
            Escrow escrow = handler.deals(i);
            if (escrow.delivery().kind != CounterpartKind.OnChain) continue;
            uint256 held = deliveryToken.balanceOf(address(escrow));
            State s = escrow.state();
            bool delivered = s == State.Settled || s == State.PaymentHeld;
            if (delivered) toBuyer += escrow.delivery().amountOrId;
            uint256 expected = escrow.delivery().fulfilled && !delivered ? escrow.delivery().amountOrId : 0;
            assertEq(held, expected, "delivery custody");
        }
        assertEq(deliveryToken.balanceOf(buyer), toBuyer, "buyer received every settled delivery");
    }

    /// @dev I-C17: no deal is settled before its hold ends.
    function invariant_NoSettlementDuringHold() external view {
        assertFalse(handler.ghostSettledDuringHold());
    }

    /// @dev I-C4, I-C5: states only move forward.
    function invariant_StatesNeverGoBack() external view {
        assertFalse(handler.ghostStateWentBack());
    }

    function _createWithId(Voucher memory v, bytes32 id) private returns (Escrow) {
        v.escrowId = id;
        return _createDeal(v);
    }
}
