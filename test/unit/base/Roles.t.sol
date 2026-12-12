// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Roles} from "../../../src/libraries/Roles.sol";
import {BaseTest} from "../../utils/BaseTest.sol";

/// @title Role ids
/// @notice Pins the role table from the constants catalog: the backend, the signer and the deploy scripts depend on
/// these numbers.
contract RolesTest is BaseTest {
    function test_Roles_IdsMatchCatalog() public pure {
        assertEq(Roles.ADMIN_ROLE, 0);
        assertEq(Roles.BRL_MINTER, 1);
        assertEq(Roles.ATTESTOR, 2);
        assertEq(Roles.SETTLER, 3);
        assertEq(Roles.TERMS_APPROVER, 4);
        assertEq(Roles.KYC_REGISTRAR, 5);
        assertEq(Roles.AUDIT_ANCHOR, 6);
        assertEq(Roles.ARBITER, 7);
        assertEq(Roles.PAUSER, 8);
        assertEq(Roles.GUARDIAN, 9);
        assertEq(Roles.ROLE_ADMIN_SAFE, 10);
        assertEq(Roles.PAYMENT_REVERSER, 11);
    }

    function test_Roles_AreUnique() public pure {
        uint64[12] memory ids = [
            Roles.ADMIN_ROLE,
            Roles.BRL_MINTER,
            Roles.ATTESTOR,
            Roles.SETTLER,
            Roles.TERMS_APPROVER,
            Roles.KYC_REGISTRAR,
            Roles.AUDIT_ANCHOR,
            Roles.ARBITER,
            Roles.PAUSER,
            Roles.GUARDIAN,
            Roles.ROLE_ADMIN_SAFE,
            Roles.PAYMENT_REVERSER
        ];
        for (uint256 i; i < ids.length; ++i) {
            for (uint256 j = i + 1; j < ids.length; ++j) {
                assertTrue(ids[i] != ids[j], "duplicate role id");
            }
        }
    }

    /// @dev Role 0 is the admin of OpenZeppelin's AccessManager itself, and none of our roles is the PUBLIC_ROLE.
    function test_Roles_AdminAndPublicMatchAccessManager() public view {
        assertEq(Roles.ADMIN_ROLE, accessManager.ADMIN_ROLE());
        assertTrue(Roles.PAYMENT_REVERSER < accessManager.PUBLIC_ROLE());
    }

    /// @dev D101: an operational role only takes effect 48 h after it is granted.
    function test_Roles_OperationalGrantDelayIs48Hours() public pure {
        assertEq(Roles.OPERATIONAL_GRANT_DELAY, 48 hours);
    }

    /// @dev The helper binds the `restricted` function to the role, as the DeploymentBootstrap will (D96).
    function test_SetFunctionRole_BindsSelectorToRole() public {
        address target = makeAddr("target");
        bytes4 selector = bytes4(keccak256("setKyc(address,uint64)"));
        _setFunctionRole(target, selector, Roles.KYC_REGISTRAR);
        assertEq(accessManager.getTargetFunctionRole(target, selector), Roles.KYC_REGISTRAR);
    }

    function test_GrantRole_ActiveImmediatelyWithoutDelay() public {
        _grantRole(Roles.KYC_REGISTRAR, platformSigner);
        (bool isMember, uint32 executionDelay) = accessManager.hasRole(Roles.KYC_REGISTRAR, platformSigner);
        assertTrue(isMember);
        assertEq(executionDelay, 0);
    }
}
