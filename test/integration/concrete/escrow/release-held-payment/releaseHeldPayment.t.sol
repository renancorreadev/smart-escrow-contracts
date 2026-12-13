// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Escrow} from "../../../../../src/Escrow.sol";
import {IEscrow} from "../../../../../src/interfaces/IEscrow.sol";
import {State, Voucher} from "../../../../../src/types/EscrowTypes.sol";
import {Escrow_Base_Test} from "../Escrow.Base.t.sol";

/// @dev Mirrors releaseHeldPayment.tree; every leaf is one test (D26, D44, D73, D77, D91).
contract ReleaseHeldPayment_Escrow_Integration_Concrete_Test is Escrow_Base_Test {
    Escrow internal escrow;
    uint256 internal net;

    function setUp() public override {
        Escrow_Base_Test.setUp();
        escrow = _readyOffChainDeal();
        _passHold(escrow);
        vm.prank(platformSigner);
        registry.revokeKyc(seller);
        vm.prank(buyer);
        escrow.settle();
        net = escrow.heldNetAmount();
    }

    function test_RevertGiven_SystemPaused() external {
        _setKyc(seller);
        vm.prank(safe);
        escrowFactory.pause();
        vm.expectRevert(IEscrow.EnforcedPause.selector);
        escrow.releaseHeldPayment();
    }

    function test_RevertGiven_StateNotPaymentHeld() external {
        Escrow ready = _readyOffChainDealWithId(keccak256("deal-ready"));
        vm.expectRevert(abi.encodeWithSelector(IEscrow.InvalidState.selector, State.Ready));
        ready.releaseHeldPayment();
    }

    function test_RevertGiven_HolderStillLacksKyc() external {
        vm.expectRevert(abi.encodeWithSelector(IEscrow.HolderNotVerified.selector, seller));
        escrow.releaseHeldPayment();
    }

    /// @dev Traceability: test_ReleaseHeldPayment_ByAnyone (D73).
    function test_GivenHolderRegainedKyc() external {
        _setKyc(seller);
        // it should emit {HeldPaymentReleased}.
        vm.expectEmit(address(escrow));
        emit IEscrow.HeldPaymentReleased(escrow.escrowId(), seller, net);
        // it should accept any caller.
        vm.prank(stranger);
        escrow.releaseHeldPayment();

        // it should move to Settled.
        assertEq(uint8(escrow.state()), uint8(State.Settled));
        // it should burn the held BRL and the receivable.
        assertEq(escrow.heldNetAmount(), 0);
        assertEq(brl.balanceOf(address(escrow)), 0);
        assertEq(brl.totalSupply(), 0);
        assertEq(nft.escrowOf(uint256(escrow.escrowId())), address(0));
    }

    /// @dev D26: in PaymentHeld the receivable is not locked; a verified assignee becomes the one who is paid.
    function test_GivenReceivableAssignedToAVerifiedAccount() external {
        address assignee = makeAddr("assignee");
        _setKyc(assignee);
        uint256 tokenId = uint256(escrow.escrowId());
        vm.prank(seller);
        nft.transferFrom(seller, assignee, tokenId);

        vm.expectEmit(address(escrow));
        emit IEscrow.HeldPaymentReleased(escrow.escrowId(), assignee, net);
        escrow.releaseHeldPayment();
        // it should release to the new holder.
        assertEq(uint8(escrow.state()), uint8(State.Settled));
    }

    function _readyOffChainDealWithId(bytes32 id) private returns (Escrow ready) {
        _setKyc(seller);
        Voucher memory v = _offChainVoucher();
        v.escrowId = id;
        ready = _createDeal(v);
        _fund(ready);
        _attest(ready);
    }
}
