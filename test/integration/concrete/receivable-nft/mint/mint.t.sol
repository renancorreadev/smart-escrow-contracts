// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

import {IReceivableNFT} from "../../../../../src/interfaces/IReceivableNFT.sol";
import {ReceivableNFT_Base_Test} from "../ReceivableNFT.Base.t.sol";

/// @dev Mirrors mint.tree; every leaf is one test.
contract Mint_ReceivableNFT_Integration_Concrete_Test is ReceivableNFT_Base_Test {
    function test_RevertWhen_CallerNotRegisteredEscrow() external {
        vm.expectRevert(abi.encodeWithSelector(IReceivableNFT.NotEscrow.selector, stranger));
        vm.prank(stranger);
        nft.mint(seller);
    }

    /// @dev Traceability: test_RevertWhen_ReceivableToUnverified (mint, D104).
    function test_RevertWhen_SellerNotVerified() external whenCallerRegisteredEscrow {
        vm.expectRevert(abi.encodeWithSelector(IReceivableNFT.RecipientNotVerified.selector, stranger));
        vm.prank(address(escrow));
        nft.mint(stranger);
    }

    function test_RevertGiven_ReceivableAlreadyMinted() external whenCallerRegisteredEscrow whenSellerVerified {
        _mintToSeller();
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidSender.selector, address(0)));
        vm.prank(address(escrow));
        nft.mint(seller);
    }

    function test_GivenReceivableNotMinted() external whenCallerRegisteredEscrow whenSellerVerified {
        // it should emit {Transfer} from the zero address.
        vm.expectEmit(address(nft));
        emit IERC721.Transfer(address(0), seller, uint256(ESCROW_ID));

        vm.prank(address(escrow));
        uint256 minted = nft.mint(seller);

        // it should mint the token id equal to the escrow id to the seller.
        assertEq(minted, uint256(ESCROW_ID));
        assertEq(nft.ownerOf(minted), seller);
        assertEq(nft.balanceOf(seller), 1);
        // it should record the escrow of the token.
        assertEq(nft.escrowOf(minted), address(escrow));
    }
}
