// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IAccessManaged} from "@openzeppelin/contracts/access/manager/IAccessManaged.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {ERC1967Utils} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Utils.sol";
import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";

import {ReceivableNFT} from "../../../src/ReceivableNFT.sol";
import {IReceivableNFT} from "../../../src/interfaces/IReceivableNFT.sol";
import {Constants} from "../../../src/libraries/Constants.sol";
import {ReceivableNFT_Base_Test} from "../../integration/concrete/receivable-nft/ReceivableNFT.Base.t.sol";
import {MockEscrow} from "../../mocks/MockEscrow.sol";
import {ReentrantReceiver} from "../../mocks/ReentrantReceiver.sol";

/// @title ReceivableNFT unit tests
/// @notice Deployment, metadata, upgrade authorization, storage layout, approvals, reentrancy and the transfer rules
/// under fuzzing.
contract ReceivableNFT_Unit_Test is ReceivableNFT_Base_Test {
    bytes32 internal constant NAMESPACE_SLOT =
        keccak256(abi.encode(uint256(keccak256("smartescrow.storage.ReceivableNFT")) - 1)) & ~bytes32(uint256(0xff));

    /* ---------------------------------------------------------------- deployment */

    function test_Constructor_SetsImmutables() external view {
        assertEq(address(nft.FACTORY()), address(factory));
        assertEq(address(nft.IDENTITY_REGISTRY()), address(registry));
    }

    function test_RevertWhen_ConstructorFactoryZero() external {
        vm.expectRevert(abi.encodeWithSelector(IReceivableNFT.InvalidAccount.selector, address(0)));
        new ReceivableNFT(address(0), address(registry));
    }

    function test_RevertWhen_ConstructorRegistryZero() external {
        vm.expectRevert(abi.encodeWithSelector(IReceivableNFT.InvalidAccount.selector, address(0)));
        new ReceivableNFT(address(factory), address(0));
    }

    /// @dev OPEN-33: name and symbol.
    function test_Initialize_SetsAuthorityAndMetadata() external view {
        assertEq(nft.authority(), address(accessManager));
        assertEq(nft.name(), Constants.RECEIVABLE_NAME);
        assertEq(nft.symbol(), Constants.RECEIVABLE_SYMBOL);
    }

    function test_RevertWhen_InitializeWithZeroAccessManager() external {
        vm.expectRevert(abi.encodeWithSelector(IReceivableNFT.InvalidAccount.selector, address(0)));
        new ERC1967Proxy(address(implementation), abi.encodeCall(ReceivableNFT.initialize, (address(0))));
    }

    /// @dev ADR 0002, T25: nobody can take over the implementation by initializing it.
    function test_RevertWhen_InitializeOnImplementation() external {
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        implementation.initialize(address(accessManager));
    }

    function test_RevertWhen_InitializeTwice() external {
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        nft.initialize(stranger);
    }

    /* ---------------------------------------------------------------- upgrade */

    function test_UpgradeToAndCall_ByTimelockKeepsState() external {
        _mintToSeller();

        ReceivableNFT newImplementation = new ReceivableNFT(address(factory), address(registry));
        vm.prank(timelock);
        nft.upgradeToAndCall(address(newImplementation), "");

        assertEq(vm.load(address(nft), ERC1967Utils.IMPLEMENTATION_SLOT), _toBytes32(address(newImplementation)));
        assertEq(nft.ownerOf(tokenId), seller, "owner survives the upgrade");
        assertEq(nft.escrowOf(tokenId), address(escrow), "escrow survives the upgrade");
    }

    function test_RevertWhen_UpgradeByStranger() external {
        ReceivableNFT newImplementation = new ReceivableNFT(address(factory), address(registry));
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, stranger));
        vm.prank(stranger);
        nft.upgradeToAndCall(address(newImplementation), "");
    }

    /// @dev A registered escrow mints and burns, but never upgrades the receivable.
    function test_RevertWhen_UpgradeByEscrow() external {
        ReceivableNFT newImplementation = new ReceivableNFT(address(factory), address(registry));
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, address(escrow)));
        vm.prank(address(escrow));
        nft.upgradeToAndCall(address(newImplementation), "");
    }

    /* ---------------------------------------------------------------- storage (ERC-7201) */

    function test_Storage_UsesErc7201Namespace() external {
        _mintToSeller();
        bytes32 entrySlot = keccak256(abi.encode(tokenId, NAMESPACE_SLOT));
        assertEq(vm.load(address(nft), entrySlot), _toBytes32(address(escrow)));
    }

    /* ---------------------------------------------------------------- approvals (D104) */

    /// @dev Approving moves nothing, so it works while paused and locked; the transfer itself is still blocked.
    function test_Approve_AllowedWhilePausedAndLocked() external {
        _mintToSeller();
        factory.setPaused(true);
        escrow.setReceivableTransferLocked(true);

        vm.startPrank(seller);
        nft.approve(assignee, tokenId);
        nft.setApprovalForAll(assignee, true);
        vm.stopPrank();
        assertEq(nft.getApproved(tokenId), assignee);
        assertTrue(nft.isApprovedForAll(seller, assignee));

        vm.expectRevert(IReceivableNFT.EnforcedPause.selector);
        vm.prank(assignee);
        nft.transferFrom(seller, assignee, tokenId);
    }

    /// @dev KYC is checked at the time of each transfer: an assignee whose KYC was revoked keeps the token but cannot
    /// receive another one, and can still pass its token to a verified account.
    function test_RevokedHolder_CanStillAssignToVerified() external {
        _mintToSeller();
        vm.prank(seller);
        nft.transferFrom(seller, assignee, tokenId);
        _revokeKyc(assignee);

        address verified = makeAddr("verified");
        _setKyc(verified);
        vm.prank(assignee);
        nft.transferFrom(assignee, verified, tokenId);
        assertEq(nft.ownerOf(tokenId), verified);
    }

    /* ---------------------------------------------------------------- reentrancy */

    /// @dev A receiver re-entering from onERC721Received starts a new transfer, which goes through the same rules: to
    /// an unverified target it reverts, and the outer transfer completes with the receiver as owner.
    function test_Reentrancy_NestedTransferFollowsRules() external {
        _mintToSeller();
        ReentrantReceiver receiver = new ReentrantReceiver();
        _setKyc(address(receiver));
        receiver.setTarget(stranger);

        vm.prank(seller);
        nft.safeTransferFrom(seller, address(receiver), tokenId);

        assertTrue(receiver.reentered());
        assertFalse(receiver.nestedSucceeded());
        assertEq(
            receiver.nestedRevertData(), abi.encodeWithSelector(IReceivableNFT.RecipientNotVerified.selector, stranger)
        );
        assertEq(nft.ownerOf(tokenId), address(receiver));
    }

    /// @dev The nested transfer to a verified target succeeds as an ordinary transfer by the new owner: the state of the
    /// outer transfer was already written before the callback.
    function test_Reentrancy_NestedTransferToVerifiedIsOrdinary() external {
        _mintToSeller();
        ReentrantReceiver receiver = new ReentrantReceiver();
        _setKyc(address(receiver));
        receiver.setTarget(assignee);

        vm.prank(seller);
        nft.safeTransferFrom(seller, address(receiver), tokenId);

        assertTrue(receiver.nestedSucceeded());
        assertEq(nft.ownerOf(tokenId), assignee);
        assertEq(nft.balanceOf(address(receiver)), 0);
        assertEq(nft.balanceOf(seller), 0);
    }

    /* ---------------------------------------------------------------- escrow binding */

    /// @dev Defense in depth: a second registered escrow reporting the same escrowId (impossible through the factory,
    /// which consumes each voucher once) can neither burn nor re-mint the receivable of the first deal.
    function test_RevertWhen_CloneEscrowWithSameIdBurnsOrMints() external {
        _mintToSeller();
        MockEscrow clone = new MockEscrow(ESCROW_ID);
        factory.setEscrow(address(clone), true);

        vm.expectRevert(abi.encodeWithSelector(IReceivableNFT.NotEscrow.selector, address(clone)));
        vm.prank(address(clone));
        nft.burn();

        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidSender.selector, address(0)));
        vm.prank(address(clone));
        nft.mint(assignee);

        assertEq(nft.ownerOf(tokenId), seller);
        assertEq(nft.escrowOf(tokenId), address(escrow));
    }

    /* ---------------------------------------------------------------- misconfigured deployment */

    /// @dev If the predicted FACTORY has no code, mint fails closed.
    function test_FactoryWithoutCode_MintFailsClosed() external {
        ReceivableNFT orphan = ReceivableNFT(
            address(
                new ERC1967Proxy(
                    address(new ReceivableNFT(makeAddr("wrongFactory"), address(registry))),
                    abi.encodeCall(ReceivableNFT.initialize, (address(accessManager)))
                )
            )
        );
        vm.expectRevert();
        vm.prank(address(escrow));
        orphan.mint(seller);
    }

    /* ---------------------------------------------------------------- fuzz */

    /// @dev D72: the token id is the escrow id, for any id.
    function testFuzz_Mint_TokenIdIsEscrowId(bytes32 escrowId) external {
        MockEscrow deal = new MockEscrow(escrowId);
        factory.setEscrow(address(deal), true);
        vm.prank(address(deal));
        uint256 minted = nft.mint(seller);
        assertEq(minted, uint256(escrowId));
        assertEq(nft.escrowOf(minted), address(deal));
    }

    /// @dev A transfer succeeds if and only if the system is not paused, the receivable is not locked and the recipient
    /// has KYC, on every route (D26, D60, D91; I-C7, I-C8).
    function testFuzz_TransferRules(bool paused, bool locked, bool recipientVerified, uint8 routeIndex) external {
        _mintToSeller();
        Route route = _route(bound(routeIndex, 0, ROUTE_COUNT - 1));
        address to = recipientVerified ? assignee : stranger;
        factory.setPaused(paused);
        escrow.setReceivableTransferLocked(locked);

        if (paused) {
            vm.expectRevert(IReceivableNFT.EnforcedPause.selector);
        } else if (locked) {
            vm.expectRevert(abi.encodeWithSelector(IReceivableNFT.ReceivableLocked.selector, tokenId));
        } else if (!recipientVerified) {
            vm.expectRevert(abi.encodeWithSelector(IReceivableNFT.RecipientNotVerified.selector, to));
        }
        _transfer(route, seller, seller, to);

        assertEq(nft.ownerOf(tokenId), (!paused && !locked && recipientVerified) ? to : seller);
    }

    /// @dev Any account outside the factory registry is rejected by mint and burn.
    function testFuzz_RevertWhen_MintOrBurnByNonEscrow(address caller) external {
        vm.assume(caller != address(escrow));
        vm.expectRevert(abi.encodeWithSelector(IReceivableNFT.NotEscrow.selector, caller));
        vm.prank(caller);
        nft.mint(seller);

        vm.expectRevert(abi.encodeWithSelector(IReceivableNFT.NotEscrow.selector, caller));
        vm.prank(caller);
        nft.burn();
    }

    function _toBytes32(address account) private pure returns (bytes32) {
        return bytes32(uint256(uint160(account)));
    }
}
