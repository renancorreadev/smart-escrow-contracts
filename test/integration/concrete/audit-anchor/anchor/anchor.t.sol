// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IAccessManaged} from "@openzeppelin/contracts/access/manager/IAccessManaged.sol";

import {IAuditAnchor} from "../../../../../src/interfaces/IAuditAnchor.sol";
import {Constants} from "../../../../../src/libraries/Constants.sol";
import {AuditAnchor_Base_Test} from "../AuditAnchor.Base.t.sol";

/// @dev Mirrors anchor.tree; every leaf is one test.
contract Anchor_AuditAnchor_Integration_Concrete_Test is AuditAnchor_Base_Test {
    function test_RevertWhen_CallerLacksAuditAnchorRole() external {
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, stranger));
        vm.prank(stranger);
        auditAnchor.anchor(ROOT, 1, 10);
    }

    function test_RevertWhen_RootEmpty() external whenCallerHasAuditAnchorRole {
        vm.expectRevert(IAuditAnchor.EmptyRoot.selector);
        auditAnchor.anchor(bytes32(0), 1, 10);
    }

    function test_RevertWhen_FromSeqNotNext() external whenCallerHasAuditAnchorRole whenRootNotEmpty {
        vm.expectRevert(abi.encodeWithSelector(IAuditAnchor.NonSequentialAnchor.selector, 1, 2));
        auditAnchor.anchor(ROOT, 2, 10);
    }

    function test_RevertWhen_ToSeqBelowFromSeq()
        external
        whenCallerHasAuditAnchorRole
        whenRootNotEmpty
        whenFromSeqNext
    {
        auditAnchor.anchor(ROOT, 1, 10);
        vm.expectRevert(abi.encodeWithSelector(IAuditAnchor.InvalidRange.selector, 11, 10));
        auditAnchor.anchor(keccak256("batch-2"), 11, 10);
    }

    /// @dev OPEN-32: one call cannot move the sequence by more than AUDIT_MAX_BATCH_SIZE events.
    function test_RevertWhen_BatchAboveMaxSize()
        external
        whenCallerHasAuditAnchorRole
        whenRootNotEmpty
        whenFromSeqNext
        whenToSeqNotBelowFromSeq
    {
        uint64 maxSize = Constants.AUDIT_MAX_BATCH_SIZE;
        vm.expectRevert(abi.encodeWithSelector(IAuditAnchor.BatchTooLarge.selector, maxSize + 1, maxSize));
        auditAnchor.anchor(ROOT, 1, maxSize + 1);
    }

    /// @dev D91: the audit trail keeps working during an incident. The anchor never reads the pause.
    function test_GivenSystemPaused()
        external
        whenCallerHasAuditAnchorRole
        whenRootNotEmpty
        whenFromSeqNext
        whenToSeqNotBelowFromSeq
        whenBatchWithinMaxSize
    {
        factory.setPaused(true);

        // it should anchor the range.
        auditAnchor.anchor(ROOT, 1, 10);
        assertEq(auditAnchor.lastToSeq(), 10);
    }

    function test_GivenSystemNotPaused()
        external
        whenCallerHasAuditAnchorRole
        whenRootNotEmpty
        whenFromSeqNext
        whenToSeqNotBelowFromSeq
        whenBatchWithinMaxSize
    {
        // it should emit {Anchored}.
        vm.expectEmit(address(auditAnchor));
        emit IAuditAnchor.Anchored(1, 10, ROOT);

        auditAnchor.anchor(ROOT, 1, 10);

        // it should store the root under to seq.
        assertEq(auditAnchor.rootOf(10), ROOT);
        // it should advance last to seq.
        assertEq(auditAnchor.lastToSeq(), 10);
    }
}
