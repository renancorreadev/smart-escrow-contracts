// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

import {IReceivableNFT} from "../../../../../src/interfaces/IReceivableNFT.sol";
import {MockEscrow} from "../../../../mocks/MockEscrow.sol";
import {ReceivableNFT_Base_Test} from "../ReceivableNFT.Base.t.sol";

/// @dev Mirrors burn.tree; every leaf is one test.
contract Burn_ReceivableNFT_Integration_Concrete_Test is ReceivableNFT_Base_Test {
    /// @dev An account without code gets NotEscrow, not a failed decode of escrowId().
    function test_RevertWhen_CallerNotRegisteredEscrow() external {
        vm.expectRevert(abi.encodeWithSelector(IReceivableNFT.NotEscrow.selector, stranger));
        vm.prank(stranger);
        nft.burn();
    }

    /// @dev Another registered escrow cannot burn this deal's receivable.
    function test_RevertWhen_CallerNotTokenEscrow() external whenCallerRegisteredEscrow {
        _mintToSeller();
        MockEscrow otherEscrow = new MockEscrow(keccak256("deal-2"));
        factory.setEscrow(address(otherEscrow), true);

        vm.expectRevert(abi.encodeWithSelector(IReceivableNFT.NotEscrow.selector, address(otherEscrow)));
        vm.prank(address(otherEscrow));
        nft.burn();
        assertEq(nft.ownerOf(tokenId), seller);
    }

    /// @dev The deal's outcome decides: no lock, pause or KYC rule applies to the burn.
    function test_GivenReceivableLockedAndSystemPaused() external whenCallerRegisteredEscrow whenCallerTokenEscrow {
        escrow.setReceivableTransferLocked(true);
        factory.setPaused(true);
        _revokeKyc(seller);

        vm.prank(address(escrow));
        nft.burn();

        // it should burn the token anyway.
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, tokenId));
        nft.ownerOf(tokenId);
    }

    function test_GivenHolderIsAnAssignee() external whenCallerRegisteredEscrow whenCallerTokenEscrow {
        vm.prank(seller);
        nft.transferFrom(seller, assignee, tokenId);

        // it should emit {Transfer} to the zero address.
        vm.expectEmit(address(nft));
        emit IERC721.Transfer(assignee, address(0), tokenId);

        vm.prank(address(escrow));
        nft.burn();

        // it should burn the token from the assignee.
        assertEq(nft.balanceOf(assignee), 0);
        // it should clear the escrow of the token.
        assertEq(nft.escrowOf(tokenId), address(0));
    }
}
