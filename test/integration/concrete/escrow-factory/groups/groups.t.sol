// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IAccessManaged} from "@openzeppelin/contracts/access/manager/IAccessManaged.sol";
import {UpgradeableBeacon} from "@openzeppelin/contracts/proxy/beacon/UpgradeableBeacon.sol";

import {IEscrowFactory} from "../../../../../src/interfaces/IEscrowFactory.sol";
import {Voucher} from "../../../../../src/types/EscrowTypes.sol";
import {MockEscrowImplementation} from "../../../../mocks/MockEscrowImplementation.sol";
import {EscrowFactory_Base_Test} from "../EscrowFactory.Base.t.sol";

/// @dev Mirrors groups.tree; every leaf is one test (D122, PROP-36, PROP-37, T52).
contract Groups_EscrowFactory_Integration_Concrete_Test is EscrowFactory_Base_Test {
    MockEscrowImplementation internal implementationV2;

    function setUp() public override {
        EscrowFactory_Base_Test.setUp();
        implementationV2 = new MockEscrowImplementation(address(escrowFactory), address(nft), 2);
    }

    /* ---------------------------------------------------------------- createGroup */

    function test_RevertWhen_CreateGroup_CallerNotTimelock() external {
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, safe));
        vm.prank(safe);
        escrowFactory.createGroup(address(implementationV2));
    }

    /// @dev Traceability: test_RevertWhen_CreateGroupWithForeignImplementation. Also: no code, version zero, and a
    /// satellite implementation that exposes FACTORY() but no VERSION().
    function test_RevertWhen_ImplementationInvalid() external {
        address[5] memory candidates = [
            makeAddr("noCode"),
            address(new MockEscrowImplementation(stranger, address(nft), 2)), // foreign factory
            address(new MockEscrowImplementation(address(escrowFactory), address(nft), 0)), // version zero
            address(brl), // BrlToken proxy: FACTORY() is this factory, but there is no VERSION()
            address(accessManager) // neither
        ];
        vm.startPrank(timelock);
        for (uint256 i; i < candidates.length; ++i) {
            vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.InvalidImplementation.selector, candidates[i]));
            escrowFactory.createGroup(candidates[i]);
        }
        vm.stopPrank();
    }

    /// @dev Traceability: test_CreateGroup_DeploysBeaconOwnedByTimelock, test_CreateGroup_IncrementsId.
    function test_WhenImplementationValid() external {
        vm.recordLogs();
        vm.prank(timelock);
        uint32 groupId = escrowFactory.createGroup(address(implementationV2));

        // it should increment the group id.
        assertEq(groupId, 2);
        assertEq(escrowFactory.groupCount(), 2);
        // it should create a beacon owned by the timelock.
        UpgradeableBeacon beacon = UpgradeableBeacon(escrowFactory.beaconOf(2));
        assertEq(beacon.owner(), timelock);
        assertEq(beacon.implementation(), address(implementationV2));
        // it should emit {GroupCreated}.
        assertEq(vm.getRecordedLogs().length, 3, "OwnershipTransferred, Upgraded, GroupCreated");
        assertEq(escrowFactory.activeGroupId(), 1, "creating a group does not activate it");
    }

    /// @dev Traceability: test_RevertWhen_BeaconUpgradeNotTimelock (D20, D97, T30). Only the Timelock owns the beacon:
    /// not the Safe, not the factory admin roles, not the factory itself.
    function test_RevertWhen_BeaconUpgradeNotTimelock() external {
        UpgradeableBeacon beacon = UpgradeableBeacon(escrowFactory.beaconOf(1));
        address[3] memory callers = [safe, termsApprover, address(escrowFactory)];
        for (uint256 i; i < callers.length; ++i) {
            vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, callers[i]));
            vm.prank(callers[i]);
            beacon.upgradeTo(address(implementationV2));
        }
    }

    /* ---------------------------------------------------------------- setActiveGroup */

    function test_RevertWhen_SetActiveGroup_CallerNotTimelock() external {
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, stranger));
        vm.prank(stranger);
        escrowFactory.setActiveGroup(1);
    }

    /// @dev Traceability: test_RevertWhen_SetActiveGroupUnknown.
    function test_RevertWhen_GroupUnknown() external {
        vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.UnknownGroup.selector, 7));
        vm.prank(timelock);
        escrowFactory.setActiveGroup(7);
    }

    function test_RevertWhen_GroupAlreadyActive() external {
        vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.GroupAlreadyActive.selector, 1));
        vm.prank(timelock);
        escrowFactory.setActiveGroup(1);
    }

    /// @dev Traceability: test_SetActiveGroup_NewEscrowsUseNewBeacon, test_UpgradeGroup_DoesNotAffectOtherGroups.
    function test_WhenGroupExistsAndIsNotActive() external {
        address oldDeal = _create(_voucher());

        vm.startPrank(timelock);
        escrowFactory.createGroup(address(implementationV2));
        // it should emit {ActiveGroupChanged}.
        vm.expectEmit(address(escrowFactory));
        emit IEscrowFactory.ActiveGroupChanged(1, 2);
        escrowFactory.setActiveGroup(2);
        vm.stopPrank();

        Voucher memory v = _voucher();
        v.escrowId = keccak256("deal-2");
        v.groupId = 2;
        address newDeal = _create(v);

        // it should create new escrows in the new group.
        assertEq(escrowFactory.groupOf(newDeal), 2);
        assertEq(newDeal, escrowFactory.predictEscrowAddress(v.escrowId, 2));
        assertEq(MockEscrowImplementation(newDeal).VERSION(), 2);
        // it should keep old escrows in their group.
        assertEq(escrowFactory.groupOf(oldDeal), 1);
        assertEq(MockEscrowImplementation(oldDeal).VERSION(), 1);

        // T52: upgrading group 1 changes only the deals of group 1.
        MockEscrowImplementation implementationV3 =
            new MockEscrowImplementation(address(escrowFactory), address(nft), 3);
        UpgradeableBeacon beacon1 = UpgradeableBeacon(escrowFactory.beaconOf(1));
        vm.prank(timelock);
        beacon1.upgradeTo(address(implementationV3));
        assertEq(MockEscrowImplementation(oldDeal).VERSION(), 3);
        assertEq(MockEscrowImplementation(newDeal).VERSION(), 2);
        assertEq(MockEscrowImplementation(oldDeal).escrowId(), keccak256("deal-1"), "state survives the upgrade");
    }
}
