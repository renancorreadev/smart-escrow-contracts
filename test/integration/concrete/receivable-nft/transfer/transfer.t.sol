// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

import {IReceivableNFT} from "../../../../../src/interfaces/IReceivableNFT.sol";
import {ReceivableNFT_Base_Test} from "../ReceivableNFT.Base.t.sol";

/// @dev Mirrors transfer.tree; every leaf is one test, and every test runs on the three transfer routes
/// (transferFrom, safeTransferFrom, safeTransferFrom with data), each from a fresh snapshot.
contract Transfer_ReceivableNFT_Integration_Concrete_Test is ReceivableNFT_Base_Test {
    /// @dev Traceability: test_RevertWhen_ReceivableTransferWhilePaused (D91). The pause is checked before the lock.
    function test_RevertGiven_SystemPaused() external givenReceivableMinted {
        factory.setPaused(true);
        escrow.setReceivableTransferLocked(true);
        for (uint256 i; i < ROUTE_COUNT; ++i) {
            vm.expectRevert(IReceivableNFT.EnforcedPause.selector);
            _transfer(_route(i), seller, seller, assignee);
        }
    }

    /// @dev Traceability: test_Receivable_LockedDuringDispute, test_Receivable_LockedDuringHold (D60, PROP-38). The
    /// escrow decides when it is locked; the NFT honors it on every route.
    function test_RevertGiven_ReceivableLocked() external givenReceivableMinted givenSystemNotPaused {
        escrow.setReceivableTransferLocked(true);
        for (uint256 i; i < ROUTE_COUNT; ++i) {
            vm.expectRevert(abi.encodeWithSelector(IReceivableNFT.ReceivableLocked.selector, tokenId));
            _transfer(_route(i), seller, seller, assignee);
        }
    }

    /// @dev Traceability: test_RevertWhen_ReceivableToUnverified, on each route (D26, I-C8).
    function test_RevertWhen_RecipientNotVerified()
        external
        givenReceivableMinted
        givenSystemNotPaused
        givenReceivableNotLocked
    {
        for (uint256 i; i < ROUTE_COUNT; ++i) {
            vm.expectRevert(abi.encodeWithSelector(IReceivableNFT.RecipientNotVerified.selector, stranger));
            _transfer(_route(i), seller, seller, stranger);
        }
    }

    function test_RevertWhen_CallerNeitherOwnerNorApproved()
        external
        givenReceivableMinted
        givenSystemNotPaused
        givenReceivableNotLocked
        whenRecipientVerified
    {
        for (uint256 i; i < ROUTE_COUNT; ++i) {
            vm.expectRevert(
                abi.encodeWithSelector(IERC721Errors.ERC721InsufficientApproval.selector, assignee, tokenId)
            );
            _transfer(_route(i), assignee, seller, assignee);
        }
    }

    function test_WhenCallerOwnerOrApproved()
        external
        givenReceivableMinted
        givenSystemNotPaused
        givenReceivableNotLocked
        whenRecipientVerified
    {
        address operator = makeAddr("operator");
        vm.prank(seller);
        nft.setApprovalForAll(operator, true);

        for (uint256 i; i < ROUTE_COUNT; ++i) {
            uint256 snapshot = vm.snapshotState();
            // The owner itself on even routes, an approved operator on the odd one.
            address caller = i % 2 == 0 ? seller : operator;

            // it should emit {Transfer}.
            vm.expectEmit(address(nft));
            emit IERC721.Transfer(seller, assignee, tokenId);

            _transfer(_route(i), caller, seller, assignee);

            // it should move the token to the recipient.
            assertEq(nft.ownerOf(tokenId), assignee);
            // it should keep the escrow of the token.
            assertEq(nft.escrowOf(tokenId), address(escrow));
            vm.revertToState(snapshot);
        }
    }
}
