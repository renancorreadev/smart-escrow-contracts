// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {AccessManager} from "@openzeppelin/contracts/access/manager/AccessManager.sol";
import {Test} from "forge-std/Test.sol";

/// @title Regression tests of the Foundry base
/// @notice Pin the design assumptions that depend on versions: if the EVM or OpenZeppelin change, these tests fail
/// before any product contract does.
contract ToolchainTest is Test {
    address internal constant P256_VERIFY = address(0x100);

    // Public vector generated with OpenSSL (the private key was discarded): sha256("smart-escrow"), (r, s) and (x, y).
    bytes32 internal constant HASH = 0x20cb060b7d618864abbabd44a9b798ab449f3d8db04669cccfa5ad0eb0bf3061;
    bytes32 internal constant R = 0xf3cf6dc088582a1349c346f96fc5b1029356b0aba885205832bb28ea365d2ba6;
    bytes32 internal constant S = 0xe74d86687b557dc4145834ef4f2ca2d2355023427c108a03247ebac15545db7f;
    bytes32 internal constant X = 0x70f629db72b15eac659e9a983b476c78e71a073f72525c7e2882a0269180452b;
    bytes32 internal constant Y = 0x37854a78b2b8391bdc2a631154f02bdac774079aede15cd96ff2fbe703d8686f;

    /// @dev D118: the factory is deployed paused because a grantDelay only takes effect after the 5-day minSetback.
    function test_AccessManager_MinSetbackIsFiveDays() public {
        AccessManager manager = new AccessManager(address(this));
        assertEq(manager.minSetback(), 5 days);
    }

    /// @dev D118: raising the grantDelay from 0 to 48 h only takes effect after the minSetback, not after 48 h.
    function test_AccessManager_GrantDelayIncreaseWaitsMinSetback() public {
        AccessManager manager = new AccessManager(address(this));
        uint64 role = 1;
        uint256 start = vm.getBlockTimestamp();
        manager.setGrantDelay(role, 48 hours);
        assertEq(manager.getRoleGrantDelay(role), 0, "old delay still in force");

        vm.warp(start + 5 days - 1);
        assertEq(manager.getRoleGrantDelay(role), 0, "one second before the minSetback");

        vm.warp(start + 5 days);
        assertEq(manager.getRoleGrantDelay(role), 48 hours, "in force from the minSetback on");
    }

    /// @dev D138 / OPEN-21: Osaka EVM with the P-256 precompile (EIP-7951) to verify passkeys.
    function test_Evm_P256PrecompileAcceptsValidSignature() public view {
        (bool ok, bytes memory out) = P256_VERIFY.staticcall(abi.encode(HASH, R, S, X, Y));
        assertTrue(ok);
        assertEq(out, abi.encode(uint256(1)));
    }

    function test_Evm_P256PrecompileRejectsTamperedKey() public view {
        (bool ok, bytes memory out) = P256_VERIFY.staticcall(abi.encode(HASH, R, S, X, bytes32(uint256(Y) ^ 1)));
        assertTrue(ok);
        assertEq(out.length, 0, "an invalid signature returns empty data");
    }
}
