// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";

import {IdentityRegistry} from "../../../src/IdentityRegistry.sol";
import {ReceivableNFT} from "../../../src/ReceivableNFT.sol";
import {ReceivableNFT_Base_Test} from "../../integration/concrete/receivable-nft/ReceivableNFT.Base.t.sol";
import {MockEscrow} from "../../mocks/MockEscrow.sol";
import {MockEscrowFactory} from "../../mocks/MockEscrowFactory.sol";

/// @title Handler for the ReceivableNFT invariants
/// @notice Mints, assigns and burns the receivables of three deals while toggling the pause, the escrow locks and the
/// KYC of the accounts. Every assignment is attempted regardless of the rules; ghost variables record what was allowed.
contract ReceivableNFTHandler is Test {
    ReceivableNFT internal immutable NFT;
    IdentityRegistry internal immutable REGISTRY;
    MockEscrowFactory internal immutable FACTORY;
    address internal immutable KYC_REGISTRAR;

    MockEscrow[] public deals;
    address[] public accounts;
    mapping(uint256 tokenId => bool live) public ghostLive;
    uint256 public ghostLiveCount;
    /// @dev Set when a transfer succeeds while paused, locked, or to an account without KYC. A revert inside the
    /// handler would be swallowed (fail_on_revert = false); the invariant checks this flag instead.
    bool public ghostRuleBroken;

    constructor(
        ReceivableNFT nft,
        IdentityRegistry registry,
        MockEscrowFactory factory,
        address kycRegistrar,
        MockEscrow[] memory deals_,
        address[] memory accounts_
    ) {
        NFT = nft;
        REGISTRY = registry;
        FACTORY = factory;
        KYC_REGISTRAR = kycRegistrar;
        deals = deals_;
        accounts = accounts_;
    }

    function mint(uint256 dealIndex, uint256 sellerIndex) external {
        MockEscrow deal = _deal(dealIndex);
        uint256 tokenId = uint256(deal.escrowId());
        if (ghostLive[tokenId]) return;
        address seller = _account(sellerIndex);
        bool verified = REGISTRY.isVerified(seller);
        vm.prank(address(deal));
        try NFT.mint(seller) {
            if (!verified) ghostRuleBroken = true;
            ghostLive[tokenId] = true;
            ++ghostLiveCount;
        } catch {}
    }

    function burn(uint256 dealIndex) external {
        MockEscrow deal = _deal(dealIndex);
        uint256 tokenId = uint256(deal.escrowId());
        if (!ghostLive[tokenId]) return;
        vm.prank(address(deal));
        NFT.burn();
        ghostLive[tokenId] = false;
        --ghostLiveCount;
    }

    function assign(uint256 dealIndex, uint256 toIndex, uint8 route) external {
        MockEscrow deal = _deal(dealIndex);
        uint256 tokenId = uint256(deal.escrowId());
        if (!ghostLive[tokenId]) return;
        address owner = NFT.ownerOf(tokenId);
        address to = _account(toIndex);
        if (to == owner) return;
        bool allowed = !FACTORY.paused() && !deal.isReceivableTransferLocked() && REGISTRY.isVerified(to);

        vm.prank(owner);
        bool ok;
        uint8 r = uint8(bound(route, 0, 2));
        if (r == 0) {
            try NFT.transferFrom(owner, to, tokenId) {
                ok = true;
            } catch {}
        } else if (r == 1) {
            try NFT.safeTransferFrom(owner, to, tokenId) {
                ok = true;
            } catch {}
        } else {
            try NFT.safeTransferFrom(owner, to, tokenId, "data") {
                ok = true;
            } catch {}
        }
        if (ok != allowed) ghostRuleBroken = true;
    }

    function setPaused(bool paused) external {
        FACTORY.setPaused(paused);
    }

    function setLocked(uint256 dealIndex, bool locked) external {
        _deal(dealIndex).setReceivableTransferLocked(locked);
    }

    function setKyc(uint256 accountIndex, bool verified) external {
        address account = _account(accountIndex);
        vm.prank(KYC_REGISTRAR);
        if (verified) {
            REGISTRY.setKyc(account, uint64(vm.getBlockTimestamp() + 365 days));
        } else {
            REGISTRY.revokeKyc(account);
        }
    }

    function dealCount() external view returns (uint256) {
        return deals.length;
    }

    function accountCount() external view returns (uint256) {
        return accounts.length;
    }

    function _deal(uint256 index) private view returns (MockEscrow) {
        return deals[bound(index, 0, deals.length - 1)];
    }

    function _account(uint256 index) private view returns (address) {
        return accounts[bound(index, 0, accounts.length - 1)];
    }
}

/// @title ReceivableNFT invariants (I-C7, I-C8)
/// @notice Every assignment respects the pause, the escrow lock and the recipient's KYC; each live receivable stays
/// bound to its deal; burned receivables are gone.
contract ReceivableNFT_Invariant_Test is ReceivableNFT_Base_Test {
    ReceivableNFTHandler internal handler;

    function setUp() public override {
        ReceivableNFT_Base_Test.setUp();

        MockEscrow[] memory deals = new MockEscrow[](3);
        deals[0] = escrow;
        deals[1] = new MockEscrow(keccak256("deal-2"));
        deals[2] = new MockEscrow(keccak256("deal-3"));
        factory.setEscrow(address(deals[1]), true);
        factory.setEscrow(address(deals[2]), true);

        address[] memory accounts = new address[](4);
        accounts[0] = seller;
        accounts[1] = assignee;
        accounts[2] = buyer;
        accounts[3] = stranger;

        handler = new ReceivableNFTHandler(nft, registry, factory, platformSigner, deals, accounts);
        targetContract(address(handler));
    }

    /// @dev I-C7, I-C8: no assignment succeeded while paused or locked or to an account without KYC, and none that
    /// met every rule was refused; no mint reached an account without KYC.
    function invariant_AssignmentRulesAlwaysHold() external view {
        assertFalse(handler.ghostRuleBroken(), "a transfer broke the pause, lock or KYC rule");
    }

    /// @dev Each live receivable is bound to the deal that minted it; a burned one has no escrow and no owner.
    function invariant_ReceivableBoundToItsDeal() external view {
        uint256 n = handler.dealCount();
        for (uint256 i; i < n; ++i) {
            MockEscrow deal = handler.deals(i);
            uint256 tokenId = uint256(deal.escrowId());
            if (handler.ghostLive(tokenId)) {
                assertEq(nft.escrowOf(tokenId), address(deal), "escrow of a live receivable");
            } else {
                assertEq(nft.escrowOf(tokenId), address(0), "escrow of a burned receivable");
            }
        }
    }

    /// @dev The balances of the accounts add up to the number of live receivables: nothing is minted or lost elsewhere.
    function invariant_BalancesMatchLiveReceivables() external view {
        uint256 sum;
        uint256 n = handler.accountCount();
        for (uint256 i; i < n; ++i) {
            sum += nft.balanceOf(handler.accounts(i));
        }
        assertEq(sum, handler.ghostLiveCount(), "sum of balances");
    }
}
