// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import {AuditAnchor} from "../../../../src/AuditAnchor.sol";
import {Roles} from "../../../../src/libraries/Roles.sol";
import {BaseTest} from "../../../utils/BaseTest.sol";

/// @title AuditAnchor test base
/// @notice Deploys the implementation and the ERC1967Proxy as the deployment will, binds `anchor` to AUDIT_ANCHOR
/// (D96) and grants that role to the platform signer. Holds the BTT modifiers (bulloak --skip-modifiers).
abstract contract AuditAnchor_Base_Test is BaseTest {
    AuditAnchor internal implementation;
    AuditAnchor internal auditAnchor;

    address internal anchorer;
    bytes32 internal constant ROOT = keccak256("batch-1");

    function setUp() public virtual override {
        BaseTest.setUp();
        anchorer = platformSigner;

        implementation = new AuditAnchor();
        ERC1967Proxy proxy =
            new ERC1967Proxy(address(implementation), abi.encodeCall(AuditAnchor.initialize, (address(accessManager))));
        auditAnchor = AuditAnchor(address(proxy));
        vm.label(address(auditAnchor), "AuditAnchor");

        _setFunctionRole(address(auditAnchor), AuditAnchor.anchor.selector, Roles.AUDIT_ANCHOR);
        _grantRole(Roles.AUDIT_ANCHOR, anchorer);
    }

    modifier whenCallerHasAuditAnchorRole() {
        vm.startPrank(anchorer);
        _;
        vm.stopPrank();
    }

    modifier whenRootNotEmpty() {
        _;
    }

    modifier whenFromSeqNext() {
        _;
    }

    modifier whenToSeqNotBelowFromSeq() {
        _;
    }

    modifier whenBatchWithinMaxSize() {
        _;
    }
}
