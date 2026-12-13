// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {AccessManager} from "@openzeppelin/contracts/access/manager/AccessManager.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {Test} from "forge-std/Test.sol";

import {AuditAnchor} from "../../src/AuditAnchor.sol";
import {Constants} from "../../src/libraries/Constants.sol";
import {Roles} from "../../src/libraries/Roles.sol";

/// @title AuditAnchor symbolic properties (Halmos)
/// @notice The anchor accepts exactly the next contiguous, bounded, non-empty range, and never rewrites a root (D73,
/// OPEN-32, I-O8).
contract AuditAnchor_Symbolic_Test is Test {
    address internal constant ANCHORER = address(0xA11C);
    bytes32 internal constant FIRST_ROOT = keccak256("batch-1");
    AuditAnchor internal anchor;

    function setUp() public {
        AccessManager manager = new AccessManager(address(this));
        anchor = AuditAnchor(
            address(
                new ERC1967Proxy(address(new AuditAnchor()), abi.encodeCall(AuditAnchor.initialize, (address(manager))))
            )
        );
        bytes4[] memory selectors = new bytes4[](1);
        selectors[0] = AuditAnchor.anchor.selector;
        manager.setTargetFunctionRole(address(anchor), selectors, Roles.AUDIT_ANCHOR);
        manager.grantRole(Roles.AUDIT_ANCHOR, ANCHORER, 0);
        vm.prank(ANCHORER);
        anchor.anchor(FIRST_ROOT, 1, 10);
    }

    /// @dev A second anchor succeeds if and only if every rule holds; when it does, it records exactly that range and
    /// leaves the first root untouched.
    function check_AcceptsExactlyTheNextValidRange(bytes32 root, uint64 fromSeq, uint64 toSeq) external {
        vm.prank(ANCHORER);
        (bool ok,) = address(anchor).call(abi.encodeCall(anchor.anchor, (root, fromSeq, toSeq)));

        bool valid = root != bytes32(0) && fromSeq == 11 && toSeq >= fromSeq
            && uint256(toSeq) - fromSeq + 1 <= Constants.AUDIT_MAX_BATCH_SIZE;
        assert(ok == valid);
        assert(anchor.rootOf(10) == FIRST_ROOT);
        if (ok) {
            assert(anchor.lastToSeq() == toSeq);
            assert(anchor.rootOf(toSeq) == root);
        } else {
            assert(anchor.lastToSeq() == 10);
        }
    }

    /// @dev No account other than the AUDIT_ANCHOR holder anchors anything.
    function check_OnlyTheAnchorerAnchors(address caller, bytes32 root, uint64 fromSeq, uint64 toSeq) external {
        vm.assume(caller != ANCHORER);
        vm.prank(caller);
        (bool ok,) = address(anchor).call(abi.encodeCall(anchor.anchor, (root, fromSeq, toSeq)));
        assert(!ok);
        assert(anchor.lastToSeq() == 10);
    }
}
