// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {AccessManager} from "@openzeppelin/contracts/access/manager/AccessManager.sol";
import {Test} from "forge-std/Test.sol";

import {Constants} from "../../src/libraries/Constants.sol";
import {MockEscrowFactory} from "../mocks/MockEscrowFactory.sol";

/// @title Smart Escrow test base
/// @notice Labeled accounts, an AccessManager administered by the Timelock, a test factory, and helpers for roles,
/// amounts and time. Every contract test inherits from it.
abstract contract BaseTest is Test {
    AccessManager internal accessManager;
    MockEscrowFactory internal factory;

    // Governance (D8, D9, D41)
    address internal timelock;
    address internal safe;
    // Platform signer in the HSM: one key per role in production (ADR 0003); a single account here
    address internal platformSigner;
    // Parties (smart accounts in production; EOAs in the laboratory until M5)
    address internal buyer;
    address internal seller;
    address internal arbiter;
    address internal stranger;

    function setUp() public virtual {
        timelock = makeAddr("timelock");
        safe = makeAddr("safe");
        platformSigner = makeAddr("platformSigner");
        buyer = makeAddr("buyer");
        seller = makeAddr("seller");
        arbiter = makeAddr("arbiter");
        stranger = makeAddr("stranger");

        accessManager = new AccessManager(timelock);
        vm.label(address(accessManager), "AccessManager");
        factory = new MockEscrowFactory();
        vm.label(address(factory), "MockEscrowFactory");
    }

    /// @dev Grants `role` to `account` with no execution delay, as the Timelock would.
    function _grantRole(uint64 role, address account) internal {
        vm.prank(timelock);
        accessManager.grantRole(role, account, 0);
    }

    /// @dev Binds a `restricted` function of `target` to `role`, as the DeploymentBootstrap will (D96).
    function _setFunctionRole(address target, bytes4 selector, uint64 role) internal {
        bytes4[] memory selectors = new bytes4[](1);
        selectors[0] = selector;
        vm.prank(timelock);
        accessManager.setTargetFunctionRole(target, selectors, role);
    }

    /// @dev BRL amount (6 decimals) from whole reais.
    function _brl(uint256 reais) internal pure returns (uint256) {
        return reais * 10 ** Constants.BRL_DECIMALS;
    }

    /// @dev Moves the clock forward by `seconds_`.
    function _skip(uint256 seconds_) internal {
        vm.warp(vm.getBlockTimestamp() + seconds_);
    }
}
