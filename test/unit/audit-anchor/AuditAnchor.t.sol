// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {AuditAnchor} from "../../../src/AuditAnchor.sol";
import {IAuditAnchor} from "../../../src/interfaces/IAuditAnchor.sol";
import {Constants} from "../../../src/libraries/Constants.sol";
import {AuditAnchor_Base_Test} from "../../integration/concrete/audit-anchor/AuditAnchor.Base.t.sol";
import {IAccessManaged} from "@openzeppelin/contracts/access/manager/IAccessManaged.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {ERC1967Utils} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Utils.sol";
import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";

/// @title AuditAnchor unit tests
/// @notice Initialization, upgrade authorization, storage layout and the sequence rule (D73, D104).
contract AuditAnchor_Unit_Test is AuditAnchor_Base_Test {
    bytes32 internal constant NAMESPACE_SLOT =
        keccak256(abi.encode(uint256(keccak256("smartescrow.storage.AuditAnchor")) - 1)) & ~bytes32(uint256(0xff));

    /* ---------------------------------------------------------------- initialization */

    function test_Initialize_SetsAuthority() external view {
        assertEq(auditAnchor.authority(), address(accessManager));
        assertEq(auditAnchor.lastToSeq(), 0, "no anchor yet");
    }

    function test_RevertWhen_InitializeWithZeroAccessManager() external {
        vm.expectRevert(abi.encodeWithSelector(IAuditAnchor.InvalidAccount.selector, address(0)));
        new ERC1967Proxy(address(implementation), abi.encodeCall(AuditAnchor.initialize, (address(0))));
    }

    /// @dev ADR 0002, T25: nobody can take over the implementation by initializing it.
    function test_RevertWhen_InitializeOnImplementation() external {
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        implementation.initialize(address(accessManager));
    }

    function test_RevertWhen_InitializeTwice() external {
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        auditAnchor.initialize(stranger);
    }

    /* ---------------------------------------------------------------- upgrade (D73) */

    function test_UpgradeToAndCall_ByTimelockKeepsState() external {
        vm.prank(anchorer);
        auditAnchor.anchor(ROOT, 1, 10);

        AuditAnchor newImplementation = new AuditAnchor();
        vm.prank(timelock);
        auditAnchor.upgradeToAndCall(address(newImplementation), "");

        assertEq(
            vm.load(address(auditAnchor), ERC1967Utils.IMPLEMENTATION_SLOT),
            bytes32(uint256(uint160(address(newImplementation))))
        );
        assertEq(auditAnchor.lastToSeq(), 10, "sequence survives the upgrade");
        assertEq(auditAnchor.rootOf(10), ROOT, "roots survive the upgrade");
    }

    function test_RevertWhen_UpgradeByAnchorer() external {
        AuditAnchor newImplementation = new AuditAnchor();
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, anchorer));
        vm.prank(anchorer);
        auditAnchor.upgradeToAndCall(address(newImplementation), "");
    }

    /* ---------------------------------------------------------------- sequence rule (traceability, I-O8, T21) */

    /// @dev Traceability: test_RevertWhen_AnchorGap. A missing range would hide events from the verifier.
    function test_RevertWhen_AnchorGap() external {
        vm.startPrank(anchorer);
        auditAnchor.anchor(ROOT, 1, 10);
        vm.expectRevert(abi.encodeWithSelector(IAuditAnchor.NonSequentialAnchor.selector, 11, 12));
        auditAnchor.anchor(keccak256("batch-2"), 12, 20);
        vm.stopPrank();
    }

    /// @dev Traceability: test_RevertWhen_AnchorRepeated. A retry of the same batch is harmless: it reverts.
    function test_RevertWhen_AnchorRepeated() external {
        vm.startPrank(anchorer);
        auditAnchor.anchor(ROOT, 1, 10);
        vm.expectRevert(abi.encodeWithSelector(IAuditAnchor.NonSequentialAnchor.selector, 11, 1));
        auditAnchor.anchor(ROOT, 1, 10);
        vm.stopPrank();
    }

    /// @dev D104: the first batch starts at 1, never at 0.
    function test_RevertWhen_FirstAnchorStartsAtZero() external {
        vm.expectRevert(abi.encodeWithSelector(IAuditAnchor.NonSequentialAnchor.selector, 1, 0));
        vm.prank(anchorer);
        auditAnchor.anchor(ROOT, 0, 10);
    }

    /// @dev A single-event batch (fromSeq == toSeq) is valid.
    function test_Anchor_SingleEventBatch() external {
        vm.prank(anchorer);
        auditAnchor.anchor(ROOT, 1, 1);
        assertEq(auditAnchor.lastToSeq(), 1);
        assertEq(auditAnchor.rootOf(1), ROOT);
    }

    /// @dev Review L-01, fixed by OPEN-32: a compromised key can no longer jump the sequence to type(uint64).max,
    /// which used to make `lastToSeq + 1` overflow and block every later anchor until an upgrade.
    function test_RevertWhen_JumpToMaxSeq() external {
        vm.expectRevert(
            abi.encodeWithSelector(
                IAuditAnchor.BatchTooLarge.selector, type(uint64).max, Constants.AUDIT_MAX_BATCH_SIZE
            )
        );
        vm.prank(anchorer);
        auditAnchor.anchor(ROOT, 1, type(uint64).max);
    }

    /// @dev A batch of exactly AUDIT_MAX_BATCH_SIZE events is accepted.
    function test_Anchor_BatchAtMaxSize() external {
        vm.prank(anchorer);
        auditAnchor.anchor(ROOT, 1, Constants.AUDIT_MAX_BATCH_SIZE);
        assertEq(auditAnchor.lastToSeq(), Constants.AUDIT_MAX_BATCH_SIZE);
    }

    /// @dev Any batch above the limit reverts, wherever the sequence stands.
    function testFuzz_RevertWhen_BatchAboveMaxSize(uint64 extra) external {
        extra = uint64(bound(extra, 1, type(uint64).max - Constants.AUDIT_MAX_BATCH_SIZE - 1));
        uint64 toSeq = Constants.AUDIT_MAX_BATCH_SIZE + extra;
        vm.expectRevert(
            abi.encodeWithSelector(IAuditAnchor.BatchTooLarge.selector, toSeq, Constants.AUDIT_MAX_BATCH_SIZE)
        );
        vm.prank(anchorer);
        auditAnchor.anchor(ROOT, 1, toSeq);
    }

    /* ---------------------------------------------------------------- storage (ERC-7201) */

    function test_Storage_UsesErc7201Namespace() external {
        vm.prank(anchorer);
        auditAnchor.anchor(ROOT, 1, 10);

        // lastToSeq sits in the first slot of the namespace; rootOf is the mapping in the second one.
        assertEq(uint256(vm.load(address(auditAnchor), NAMESPACE_SLOT)), 10);
        bytes32 rootSlot = keccak256(abi.encode(uint256(10), uint256(NAMESPACE_SLOT) + 1));
        assertEq(vm.load(address(auditAnchor), rootSlot), ROOT);
    }

    /* ---------------------------------------------------------------- fuzz */

    /// @dev Any batch of contiguous ranges is accepted, and each root is stored under its toSeq.
    function testFuzz_Anchor_ContiguousRanges(uint8 batches, uint32 seed) external {
        batches = uint8(bound(batches, 1, 20));
        vm.startPrank(anchorer);
        uint64 from = 1;
        for (uint256 i; i < batches; ++i) {
            uint64 size = uint64(bound(uint256(keccak256(abi.encode(seed, i))), 1, 1000));
            uint64 to = from + size - 1;
            bytes32 root = keccak256(abi.encode(seed, i, "root"));
            auditAnchor.anchor(root, from, to);
            assertEq(auditAnchor.rootOf(to), root);
            assertEq(auditAnchor.lastToSeq(), to);
            from = to + 1;
        }
        vm.stopPrank();
    }

    /// @dev Any fromSeq other than lastToSeq + 1 reverts, whatever the range.
    function testFuzz_RevertWhen_FromSeqNotNext(uint64 fromSeq, uint64 toSeq) external {
        vm.prank(anchorer);
        auditAnchor.anchor(ROOT, 1, 10);
        vm.assume(fromSeq != 11);

        vm.expectRevert(abi.encodeWithSelector(IAuditAnchor.NonSequentialAnchor.selector, 11, fromSeq));
        vm.prank(anchorer);
        auditAnchor.anchor(keccak256("batch-2"), fromSeq, toSeq);
    }
}
