// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import {IdentityRegistry} from "../../../../src/IdentityRegistry.sol";
import {ReceivableNFT} from "../../../../src/ReceivableNFT.sol";
import {Roles} from "../../../../src/libraries/Roles.sol";
import {MockEscrow} from "../../../mocks/MockEscrow.sol";
import {BaseTest} from "../../../utils/BaseTest.sol";

/// @title ReceivableNFT test base
/// @notice Deploys the real IdentityRegistry and the ReceivableNFT behind ERC1967Proxy, as the deployment will, plus one
/// test escrow registered in the test factory. The seller and an assignee have KYC; `stranger` has none. Holds the
/// BTT modifiers (bulloak --skip-modifiers).
abstract contract ReceivableNFT_Base_Test is BaseTest {
    /// @dev The three ERC-721 transfer routes; every transfer test runs on all of them.
    enum Route {
        TransferFrom,
        SafeTransferFrom,
        SafeTransferFromWithData
    }

    uint256 internal constant ROUTE_COUNT = 3;
    bytes32 internal constant ESCROW_ID = keccak256("deal-1");

    IdentityRegistry internal registry;
    ReceivableNFT internal implementation;
    ReceivableNFT internal nft;
    MockEscrow internal escrow;

    address internal assignee;
    uint256 internal tokenId;

    function setUp() public virtual override {
        BaseTest.setUp();
        assignee = makeAddr("assignee");

        IdentityRegistry registryImplementation = new IdentityRegistry(address(factory));
        registry = IdentityRegistry(
            address(
                new ERC1967Proxy(
                    address(registryImplementation),
                    abi.encodeCall(IdentityRegistry.initialize, (address(accessManager)))
                )
            )
        );
        vm.label(address(registry), "IdentityRegistry");
        _setFunctionRole(address(registry), IdentityRegistry.setKyc.selector, Roles.KYC_REGISTRAR);
        _setFunctionRole(address(registry), IdentityRegistry.revokeKyc.selector, Roles.KYC_REGISTRAR);
        _grantRole(Roles.KYC_REGISTRAR, platformSigner);
        _setKyc(seller);
        _setKyc(assignee);

        implementation = new ReceivableNFT(address(factory), address(registry));
        nft = ReceivableNFT(
            address(
                new ERC1967Proxy(
                    address(implementation), abi.encodeCall(ReceivableNFT.initialize, (address(accessManager)))
                )
            )
        );
        vm.label(address(nft), "ReceivableNFT");

        escrow = new MockEscrow(ESCROW_ID);
        vm.label(address(escrow), "MockEscrow");
        factory.setEscrow(address(escrow), true);
        tokenId = uint256(ESCROW_ID);
    }

    /// @dev Gives `account` a KYC valid for one year.
    function _setKyc(address account) internal {
        vm.prank(platformSigner);
        registry.setKyc(account, uint64(vm.getBlockTimestamp() + 365 days));
    }

    function _revokeKyc(address account) internal {
        vm.prank(platformSigner);
        registry.revokeKyc(account);
    }

    /// @dev Mints the receivable of `escrow` to the seller, as Escrow.initialize will.
    function _mintToSeller() internal {
        vm.prank(address(escrow));
        nft.mint(seller);
    }

    /// @dev Calls one of the three transfer routes as `caller`.
    function _transfer(Route route, address caller, address from, address to) internal {
        vm.prank(caller);
        if (route == Route.TransferFrom) {
            nft.transferFrom(from, to, tokenId);
        } else if (route == Route.SafeTransferFrom) {
            nft.safeTransferFrom(from, to, tokenId);
        } else {
            nft.safeTransferFrom(from, to, tokenId, "data");
        }
    }

    function _route(uint256 index) internal pure returns (Route) {
        return Route(index);
    }

    modifier whenCallerRegisteredEscrow() {
        _;
    }

    modifier whenSellerVerified() {
        _;
    }

    modifier whenCallerTokenEscrow() {
        _mintToSeller();
        _;
    }

    modifier givenReceivableMinted() {
        _mintToSeller();
        _;
    }

    modifier givenSystemNotPaused() {
        factory.setPaused(false);
        _;
    }

    modifier givenReceivableNotLocked() {
        escrow.setReceivableTransferLocked(false);
        _;
    }

    modifier whenRecipientVerified() {
        _;
    }
}
