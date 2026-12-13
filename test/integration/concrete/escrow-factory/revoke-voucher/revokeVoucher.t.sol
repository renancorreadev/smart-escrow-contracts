// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IAccessManaged} from "@openzeppelin/contracts/access/manager/IAccessManaged.sol";

import {IEscrowFactory} from "../../../../../src/interfaces/IEscrowFactory.sol";
import {VoucherStatus} from "../../../../../src/types/EscrowTypes.sol";
import {EscrowFactory_Base_Test} from "../EscrowFactory.Base.t.sol";

/// @dev Mirrors revokeVoucher.tree; every leaf is one test (D66, D91).
contract RevokeVoucher_EscrowFactory_Integration_Concrete_Test is EscrowFactory_Base_Test {
    bytes32 internal constant ESCROW_ID = keccak256("deal-1");

    function test_RevertWhen_CallerLacksTermsApproverRole() external {
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, stranger));
        vm.prank(stranger);
        escrowFactory.revokeVoucher(ESCROW_ID);
    }

    /// @dev The creation was mined first: the deal exists and the cancellation becomes a refund.
    function test_RevertGiven_VoucherUsed() external {
        _create(_voucher());
        vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.VoucherAlreadyUsed.selector, ESCROW_ID));
        vm.prank(termsApprover);
        escrowFactory.revokeVoucher(ESCROW_ID);
    }

    function test_RevertGiven_VoucherRevoked() external {
        vm.startPrank(termsApprover);
        escrowFactory.revokeVoucher(ESCROW_ID);
        vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.VoucherIsRevoked.selector, ESCROW_ID));
        escrowFactory.revokeVoucher(ESCROW_ID);
        vm.stopPrank();
    }

    /// @dev D91: revoking is always safe, so it works during an incident.
    function test_GivenSystemPaused() external {
        vm.prank(safe);
        escrowFactory.pause();
        vm.prank(termsApprover);
        escrowFactory.revokeVoucher(ESCROW_ID);
        // it should revoke the voucher.
        assertEq(uint8(escrowFactory.voucherStatus(ESCROW_ID)), uint8(VoucherStatus.Revoked));
    }

    function test_GivenSystemNotPaused() external {
        // it should emit {VoucherRevoked}.
        vm.expectEmit(address(escrowFactory));
        emit IEscrowFactory.VoucherRevoked(ESCROW_ID);
        vm.prank(termsApprover);
        escrowFactory.revokeVoucher(ESCROW_ID);
        // it should mark the voucher as revoked.
        assertEq(uint8(escrowFactory.voucherStatus(ESCROW_ID)), uint8(VoucherStatus.Revoked));
    }
}
