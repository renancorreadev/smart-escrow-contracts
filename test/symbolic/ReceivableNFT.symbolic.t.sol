// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {AccessManager} from "@openzeppelin/contracts/access/manager/AccessManager.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {Test} from "forge-std/Test.sol";

import {ReceivableNFT} from "../../src/ReceivableNFT.sol";
import {MockEscrow} from "../mocks/MockEscrow.sol";
import {MockEscrowFactory} from "../mocks/MockEscrowFactory.sol";
import {MockIdentityRegistry} from "../mocks/MockIdentityRegistry.sol";

/// @title ReceivableNFT symbolic properties (Halmos)
/// @notice An assignment succeeds if and only if the system is not paused, the escrow lock is off and the recipient
/// has KYC, on every transfer route (D26, D60, D91, I-C7, I-C8).
contract ReceivableNFT_Symbolic_Test is Test {
    address internal constant SELLER = address(0x5E11);
    address internal constant ASSIGNEE = address(0xA551);
    MockEscrowFactory internal factory;
    MockIdentityRegistry internal registry;
    MockEscrow internal escrow;
    ReceivableNFT internal nft;
    uint256 internal tokenId;

    function setUp() public {
        factory = new MockEscrowFactory();
        registry = new MockIdentityRegistry();
        AccessManager manager = new AccessManager(address(this));
        nft = ReceivableNFT(
            address(
                new ERC1967Proxy(
                    address(new ReceivableNFT(address(factory), address(registry))),
                    abi.encodeCall(ReceivableNFT.initialize, (address(manager)))
                )
            )
        );
        escrow = new MockEscrow(keccak256("deal-1"));
        factory.setEscrow(address(escrow), true);
        registry.setVerified(SELLER, true);
        vm.prank(address(escrow));
        tokenId = nft.mint(SELLER);
    }

    function check_AssignmentRules(bool paused, bool locked, bool verified, uint8 route) external {
        factory.setPaused(paused);
        escrow.setReceivableTransferLocked(locked);
        registry.setVerified(ASSIGNEE, verified);

        bytes memory data;
        if (route % 3 == 0) {
            data = abi.encodeWithSignature("transferFrom(address,address,uint256)", SELLER, ASSIGNEE, tokenId);
        } else if (route % 3 == 1) {
            data = abi.encodeWithSignature("safeTransferFrom(address,address,uint256)", SELLER, ASSIGNEE, tokenId);
        } else {
            data = abi.encodeWithSignature(
                "safeTransferFrom(address,address,uint256,bytes)", SELLER, ASSIGNEE, tokenId, bytes("x")
            );
        }
        vm.prank(SELLER);
        (bool ok,) = address(nft).call(data);

        assert(ok == (!paused && !locked && verified));
        assert(nft.ownerOf(tokenId) == (ok ? ASSIGNEE : SELLER));
        assert(nft.escrowOf(tokenId) == address(escrow));
    }

    /// @dev No account other than the token's escrow burns it.
    function check_OnlyTheEscrowBurns(address caller) external {
        vm.assume(caller != address(escrow));
        vm.prank(caller);
        (bool ok,) = address(nft).call(abi.encodeCall(nft.burn, ()));
        assert(!ok);
        assert(nft.ownerOf(tokenId) == SELLER);
    }
}
