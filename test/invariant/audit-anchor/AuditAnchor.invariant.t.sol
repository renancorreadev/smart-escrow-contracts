// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";

import {AuditAnchor} from "../../../src/AuditAnchor.sol";
import {Constants} from "../../../src/libraries/Constants.sol";
import {AuditAnchor_Base_Test} from "../../integration/concrete/audit-anchor/AuditAnchor.Base.t.sol";

/// @title Handler for the AuditAnchor invariants
/// @notice Anchors valid ranges and tries invalid ones (gaps, repeats, inverted ranges, empty roots). Ghost
/// variables keep the history of the ranges actually accepted.
contract AuditAnchorHandler is Test {
    AuditAnchor internal immutable ANCHOR;
    address internal immutable ANCHORER;

    uint64[] public ghostFrom;
    uint64[] public ghostTo;
    bytes32[] public ghostRoot;
    /// @dev Set when an invalid anchor is accepted. A revert inside the handler would be swallowed, because the
    /// invariant profile runs with fail_on_revert = false; the invariant checks this flag instead.
    bool public ghostInvalidAccepted;

    constructor(AuditAnchor anchor_, address anchorer) {
        ANCHOR = anchor_;
        ANCHORER = anchorer;
    }

    function anchorValid(uint256 size, bytes32 root) external {
        if (root == bytes32(0)) root = keccak256("non-empty");
        uint64 from = ANCHOR.lastToSeq() + 1;
        uint64 to = from + uint64(bound(size, 1, 10_000)) - 1;
        vm.prank(ANCHORER);
        ANCHOR.anchor(root, from, to);
        ghostFrom.push(from);
        ghostTo.push(to);
        ghostRoot.push(root);
    }

    /// @dev Any call here must revert; an accepted call sets ghostInvalidAccepted, which an invariant checks.
    function anchorInvalid(uint64 fromSeq, uint64 toSeq, bytes32 root, uint8 mode) external {
        uint64 next = ANCHOR.lastToSeq() + 1;
        mode = uint8(bound(mode, 0, 3));
        if (mode == 0) root = bytes32(0); // empty root
        if (mode == 1 && fromSeq == next) fromSeq = next + 1; // gap or repeat
        if (mode == 2) {
            fromSeq = next;
            toSeq = next - 1; // inverted range
            if (root == bytes32(0)) root = keccak256("non-empty");
        }
        if (mode == 3) {
            fromSeq = next;
            toSeq = uint64(bound(toSeq, next + Constants.AUDIT_MAX_BATCH_SIZE, type(uint64).max)); // batch too large
            if (root == bytes32(0)) root = keccak256("non-empty");
        }
        vm.prank(ANCHORER);
        try ANCHOR.anchor(root, fromSeq, toSeq) {
            ghostInvalidAccepted = true;
        } catch {}
    }

    function count() external view returns (uint256) {
        return ghostTo.length;
    }
}

/// @title AuditAnchor invariants (I-O8)
/// @notice The anchored ranges are contiguous from 1, never overlap, never leave a gap, and every root stays where it
/// was anchored.
contract AuditAnchor_Invariant_Test is AuditAnchor_Base_Test {
    AuditAnchorHandler internal handler;

    function setUp() public override {
        AuditAnchor_Base_Test.setUp();
        handler = new AuditAnchorHandler(auditAnchor, anchorer);
        targetContract(address(handler));
    }

    /// @dev I-O8: ranges are contiguous from 1: each starts right after the previous one ends.
    function invariant_RangesContiguousWithoutGapOrOverlap() external view {
        uint256 n = handler.count();
        uint64 expectedFrom = 1;
        for (uint256 i; i < n; ++i) {
            assertEq(handler.ghostFrom(i), expectedFrom, "gap or overlap between ranges");
            assertGe(handler.ghostTo(i), handler.ghostFrom(i), "inverted range");
            expectedFrom = handler.ghostTo(i) + 1;
        }
        assertEq(auditAnchor.lastToSeq(), expectedFrom - 1, "lastToSeq matches the end of the last range");
    }

    /// @dev Empty roots, gaps, repeats, inverted ranges and oversized batches are always rejected.
    function invariant_InvalidAnchorsAlwaysRejected() external view {
        assertFalse(handler.ghostInvalidAccepted(), "an invalid anchor was accepted");
    }

    /// @dev Anchored roots are immutable: every accepted root is still stored under its toSeq.
    function invariant_RootsNeverChange() external view {
        uint256 n = handler.count();
        for (uint256 i; i < n; ++i) {
            assertEq(auditAnchor.rootOf(handler.ghostTo(i)), handler.ghostRoot(i), "anchored root changed");
        }
    }
}
