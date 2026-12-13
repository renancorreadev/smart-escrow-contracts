// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {BeaconProxy} from "@openzeppelin/contracts/proxy/beacon/BeaconProxy.sol";
import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";

import {Escrow} from "../../../../../src/Escrow.sol";
import {IEscrow} from "../../../../../src/interfaces/IEscrow.sol";
import {Constants} from "../../../../../src/libraries/Constants.sol";
import {AssetStandard, Counterpart, CounterpartKind, State, Voucher} from "../../../../../src/types/EscrowTypes.sol";
import {Escrow_Base_Test} from "../Escrow.Base.t.sol";

/// @dev Mirrors initialize.tree; every leaf is one test (ADR 0002, D92, T25).
contract Initialize_Escrow_Integration_Concrete_Test is Escrow_Base_Test {
    function test_RevertWhen_CalledOnTheImplementation() external {
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        vm.prank(address(escrowFactory));
        escrowImpl.initialize(_offChainVoucher(), 100, 5 days);
    }

    function test_RevertWhen_ProxyAlreadyInitialized() external {
        Escrow escrow = _createDeal(_offChainVoucher());
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        vm.prank(address(escrowFactory));
        escrow.initialize(_offChainVoucher(), 100, 5 days);
    }

    /// @dev Traceability: test_RevertWhen_InitializeNotFromFactory. A proxy on the same beacon, created outside the
    /// factory, cannot be initialized by anyone else.
    function test_RevertWhen_CallerNotFactory() external {
        Escrow orphan = Escrow(address(new BeaconProxy(escrowFactory.beaconOf(2), "")));
        vm.expectRevert(abi.encodeWithSelector(IEscrow.NotFactory.selector, stranger));
        vm.prank(stranger);
        orphan.initialize(_offChainVoucher(), 100, 5 days);
    }

    /// @dev Traceability: test_Initialize_SetsVoucherFields, test_Initialize_MintsReceivableToSeller.
    function test_WhenCallerIsFactory() external {
        Voucher memory v = _erc20Voucher();
        Escrow escrow = _createDeal(v);

        // it should store the voucher fields and the snapshots.
        assertEq(escrow.escrowId(), v.escrowId);
        (address b, address s, address a) = escrow.parties();
        assertEq(b, buyer);
        assertEq(s, seller);
        assertEq(a, arbiter);
        assertEq(escrow.termsCommitment(), v.termsCommitment);
        assertEq(escrow.deadline(), v.deadline);
        assertEq(escrow.feeBps(), Constants.DEFAULT_FEE_BPS);
        assertEq(escrow.settlementHold(), Constants.DEFAULT_SETTLEMENT_HOLD);
        Counterpart memory d = escrow.delivery();
        assertEq(uint8(d.kind), uint8(CounterpartKind.OnChain));
        assertEq(uint8(d.standard), uint8(AssetStandard.ERC20));
        assertEq(d.asset, address(deliveryToken));
        assertEq(d.amountOrId, v.deliveryAmountOrId);
        // it should set the payment counterpart in BRL.
        Counterpart memory p = escrow.payment();
        assertEq(uint8(p.kind), uint8(CounterpartKind.OnChain));
        assertEq(uint8(p.standard), uint8(AssetStandard.ERC20));
        assertEq(p.asset, address(brl));
        assertEq(p.amountOrId, v.paymentAmount);
        // it should start in Active with nothing fulfilled.
        assertEq(uint8(escrow.state()), uint8(State.Active));
        assertFalse(p.fulfilled);
        assertFalse(d.fulfilled);
        assertEq(escrow.paymentFundedAt(), 0);
        assertEq(brl.balanceOf(address(escrow)), 0);
        // it should mint the receivable to the seller.
        assertEq(nft.ownerOf(uint256(v.escrowId)), seller);
        assertEq(nft.escrowOf(uint256(v.escrowId)), address(escrow));
    }
}
