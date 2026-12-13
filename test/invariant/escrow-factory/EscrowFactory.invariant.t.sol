// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";

import {EscrowFactory} from "../../../src/EscrowFactory.sol";
import {Voucher, VoucherStatus} from "../../../src/types/EscrowTypes.sol";
import {EscrowFactory_Base_Test} from "../../integration/concrete/escrow-factory/EscrowFactory.Base.t.sol";
import {MockEscrowImplementation} from "../../mocks/MockEscrowImplementation.sol";

/// @title Handler for the EscrowFactory invariants
/// @notice Creates deals from a small pool of escrow ids (so ids repeat), revokes vouchers, pauses and unpauses, and
/// creates and activates groups. Ghost variables record every deal actually created and anything that should never
/// have succeeded.
contract EscrowFactoryHandler is Test {
    EscrowFactory internal immutable FACTORY;
    address internal immutable TIMELOCK;
    address internal immutable SAFE;
    address internal immutable APPROVER;
    uint256 internal immutable APPROVER_KEY;
    uint256 internal immutable SELLER_KEY;
    address internal immutable NFT;
    Voucher internal template;

    bytes32[] public createdIds;
    mapping(bytes32 escrowId => address escrow) public ghostEscrowOf;
    mapping(address escrow => uint32 groupId) public ghostGroupOf;
    mapping(bytes32 escrowId => bool revoked) public ghostRevoked;
    /// @dev Set when a forbidden call succeeds: a second creation for an id, a creation from a revoked voucher, a
    /// creation while paused. A revert inside the handler would be swallowed (fail_on_revert = false).
    bool public ghostForbiddenAccepted;

    constructor(
        EscrowFactory factory,
        address timelock,
        address safe,
        address approver,
        uint256 approverKey,
        uint256 sellerKey,
        address nft,
        Voucher memory template_
    ) {
        FACTORY = factory;
        TIMELOCK = timelock;
        SAFE = safe;
        APPROVER = approver;
        APPROVER_KEY = approverKey;
        SELLER_KEY = sellerKey;
        NFT = nft;
        template = template_;
    }

    function create(uint8 idIndex) external {
        bytes32 escrowId = _id(idIndex);
        Voucher memory v = template;
        v.escrowId = escrowId;
        v.groupId = FACTORY.activeGroupId();
        bytes memory approverSig = _sign(APPROVER_KEY, FACTORY.hashVoucher(v));
        bytes memory sellerSig = _sign(SELLER_KEY, FACTORY.hashSellerAcceptance(v.escrowId, v.termsCommitment));
        bool wasPaused = FACTORY.paused();

        vm.prank(v.buyer);
        try FACTORY.createEscrow(v, approverSig, sellerSig) returns (address escrow) {
            if (ghostEscrowOf[escrowId] != address(0) || ghostRevoked[escrowId] || wasPaused) {
                ghostForbiddenAccepted = true;
            }
            ghostEscrowOf[escrowId] = escrow;
            ghostGroupOf[escrow] = v.groupId;
            createdIds.push(escrowId);
        } catch {}
    }

    function revoke(uint8 idIndex) external {
        bytes32 escrowId = _id(idIndex);
        vm.prank(APPROVER);
        try FACTORY.revokeVoucher(escrowId) {
            if (ghostEscrowOf[escrowId] != address(0)) ghostForbiddenAccepted = true;
            ghostRevoked[escrowId] = true;
        } catch {}
    }

    function togglePause() external {
        if (FACTORY.paused()) {
            vm.prank(TIMELOCK);
            FACTORY.unpause();
        } else {
            vm.prank(SAFE);
            FACTORY.pause();
        }
    }

    function newActiveGroup(uint16 version) external {
        uint16 v = uint16(bound(version, 1, type(uint16).max));
        vm.startPrank(TIMELOCK);
        uint32 groupId = FACTORY.createGroup(address(new MockEscrowImplementation(address(FACTORY), NFT, v)));
        FACTORY.setActiveGroup(groupId);
        vm.stopPrank();
    }

    function createdCount() external view returns (uint256) {
        return createdIds.length;
    }

    /// @dev Twelve ids: enough repeats to exercise used and revoked vouchers.
    function _id(uint8 index) private pure returns (bytes32) {
        return keccak256(abi.encode("deal", index % 12));
    }

    function _sign(uint256 key, bytes32 digest) private pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, digest);
        return abi.encodePacked(r, s, v);
    }
}

/// @title EscrowFactory invariants (I-C9, I-C19)
/// @notice Each escrow id creates at most one deal, at its predicted address, never from a revoked voucher nor while
/// paused; every deal stays in the group it was born in; voucher status matches what happened.
contract EscrowFactory_Invariant_Test is EscrowFactory_Base_Test {
    EscrowFactoryHandler internal handler;

    function setUp() public override {
        EscrowFactory_Base_Test.setUp();
        handler = new EscrowFactoryHandler(
            escrowFactory, timelock, safe, termsApprover, termsApproverKey, sellerKey, address(nft), _voucher()
        );
        // The handler acts as Timelock and Safe through pranks only; it needs no role.
        targetContract(address(handler));
    }

    /// @dev I-C9 and the pause: no second creation, no creation from a revoked voucher, none while paused.
    function invariant_ForbiddenCreationsNeverSucceed() external view {
        assertFalse(handler.ghostForbiddenAccepted(), "a forbidden creation or revocation succeeded");
    }

    /// @dev Every created deal is registered, in the group it was born in (I-C19), with its voucher used.
    function invariant_DealsStayRegisteredInTheirGroup() external view {
        uint256 n = handler.createdCount();
        for (uint256 i; i < n; ++i) {
            bytes32 escrowId = handler.createdIds(i);
            address escrow = handler.ghostEscrowOf(escrowId);
            assertEq(escrowFactory.groupOf(escrow), handler.ghostGroupOf(escrow), "group of the deal");
            assertEq(uint8(escrowFactory.voucherStatus(escrowId)), uint8(VoucherStatus.Used), "voucher used");
            assertEq(MockEscrowImplementation(escrow).escrowId(), escrowId, "deal initialized with its id");
            assertEq(nft.escrowOf(uint256(escrowId)), escrow, "receivable bound to the deal");
        }
    }
}
