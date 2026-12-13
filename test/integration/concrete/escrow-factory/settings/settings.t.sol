// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IAccessManaged} from "@openzeppelin/contracts/access/manager/IAccessManaged.sol";

import {IEscrowFactory} from "../../../../../src/interfaces/IEscrowFactory.sol";
import {Constants} from "../../../../../src/libraries/Constants.sol";
import {AssetStandard, Voucher} from "../../../../../src/types/EscrowTypes.sol";
import {MockDeliveryToken} from "../../../../mocks/MockDeliveryAssets.sol";
import {MockEscrowImplementation} from "../../../../mocks/MockEscrowImplementation.sol";
import {EscrowFactory_Base_Test} from "../EscrowFactory.Base.t.sol";

/// @dev Mirrors settings.tree; every leaf is one test. Fee (D64, D69), allowlist (D47, D63, D102) and settlement hold
/// (D133, PROP-32), all Timelock only and allowed while paused (D91).
contract Settings_EscrowFactory_Integration_Concrete_Test is EscrowFactory_Base_Test {
    /* ---------------------------------------------------------------- setFeeBps */

    function test_RevertWhen_SetFeeBps_CallerNotTimelock() external {
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, safe));
        vm.prank(safe);
        escrowFactory.setFeeBps(50);
    }

    /// @dev Traceability: test_RevertWhen_FeeAboveMax (D69, I-C3).
    function test_RevertWhen_FeeAboveMax() external {
        vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.FeeAboveMax.selector, Constants.MAX_FEE_BPS + 1));
        vm.prank(timelock);
        escrowFactory.setFeeBps(Constants.MAX_FEE_BPS + 1);
    }

    function test_WhenFeeWithinMax() external {
        vm.expectEmit(address(escrowFactory));
        emit IEscrowFactory.FeeUpdated(Constants.DEFAULT_FEE_BPS, 0);
        vm.prank(timelock);
        escrowFactory.setFeeBps(0);
        // it should store the fee and emit {FeeUpdated}.
        assertEq(escrowFactory.feeBps(), 0);

        vm.prank(timelock);
        escrowFactory.setFeeBps(Constants.MAX_FEE_BPS);
        assertEq(escrowFactory.feeBps(), Constants.MAX_FEE_BPS, "the cap itself is allowed");
    }

    /// @dev Traceability: test_FeeChange_DoesNotAffectOpenEscrow (D64).
    function test_WhenFeeWithinMax_OpenEscrowsKeepTheirFee() external {
        address open = _create(_voucher());
        vm.prank(timelock);
        escrowFactory.setFeeBps(25);

        Voucher memory v = _voucher();
        v.escrowId = keccak256("deal-2");
        address next = _create(v);

        // it should not change open escrows.
        assertEq(MockEscrowImplementation(open).feeBps(), Constants.DEFAULT_FEE_BPS);
        assertEq(MockEscrowImplementation(next).feeBps(), 25);
    }

    /* ---------------------------------------------------------------- setDeliveryAssetAllowed */

    function test_RevertWhen_SetDeliveryAsset_CallerNotTimelock() external {
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, stranger));
        vm.prank(stranger);
        escrowFactory.setDeliveryAssetAllowed(address(deliveryToken), AssetStandard.ERC20, false);
    }

    /// @dev Traceability: test_RevertWhen_AllowBrlAsDelivery (D102). Also zero and an address without code.
    function test_RevertWhen_AssetInvalid() external {
        address[3] memory assets = [address(0), address(brl), makeAddr("noCode")];
        vm.startPrank(timelock);
        for (uint256 i; i < assets.length; ++i) {
            vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.InvalidAsset.selector, assets[i]));
            escrowFactory.setDeliveryAssetAllowed(assets[i], AssetStandard.ERC20, true);
        }
        vm.stopPrank();
    }

    /// @dev D63: only ERC-20 and ERC-721 can be allowed.
    function test_RevertWhen_AllowingWithInvalidStandard() external {
        vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.InvalidStandard.selector, AssetStandard.None));
        vm.prank(timelock);
        escrowFactory.setDeliveryAssetAllowed(address(deliveryToken), AssetStandard.None, true);
    }

    function test_WhenAllowingWithValidStandard() external {
        MockDeliveryToken other = new MockDeliveryToken();
        vm.expectEmit(address(escrowFactory));
        emit IEscrowFactory.DeliveryAssetUpdated(address(other), AssetStandard.ERC20, true);
        vm.prank(timelock);
        escrowFactory.setDeliveryAssetAllowed(address(other), AssetStandard.ERC20, true);
        // it should store the standard and emit {DeliveryAssetUpdated}.
        assertEq(uint8(escrowFactory.deliveryAssets(address(other))), uint8(AssetStandard.ERC20));
    }

    /// @dev Removing ignores the standard argument and stores None; works while paused (D91).
    function test_WhenRemoving() external {
        vm.prank(safe);
        escrowFactory.pause();

        vm.expectEmit(address(escrowFactory));
        emit IEscrowFactory.DeliveryAssetUpdated(address(deliveryToken), AssetStandard.None, false);
        vm.prank(timelock);
        escrowFactory.setDeliveryAssetAllowed(address(deliveryToken), AssetStandard.ERC721, false);
        // it should store none and emit {DeliveryAssetUpdated}.
        assertEq(uint8(escrowFactory.deliveryAssets(address(deliveryToken))), uint8(AssetStandard.None));
    }

    /* ---------------------------------------------------------------- setSettlementHold */

    function test_RevertWhen_SetSettlementHold_CallerNotTimelock() external {
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, stranger));
        vm.prank(stranger);
        escrowFactory.setSettlementHold(2 days);
    }

    /// @dev Traceability: test_RevertWhen_SettlementHoldOutOfBounds (PROP-32): 1 to 30 days.
    function test_RevertWhen_HoldOutOfBounds() external {
        uint32[2] memory holds = [Constants.MIN_SETTLEMENT_HOLD - 1, Constants.MAX_SETTLEMENT_HOLD + 1];
        vm.startPrank(timelock);
        for (uint256 i; i < holds.length; ++i) {
            vm.expectRevert(abi.encodeWithSelector(IEscrowFactory.InvalidSettlementHold.selector, holds[i]));
            escrowFactory.setSettlementHold(holds[i]);
        }
        vm.stopPrank();
    }

    function test_WhenHoldWithinBounds() external {
        vm.expectEmit(address(escrowFactory));
        emit IEscrowFactory.SettlementHoldUpdated(Constants.DEFAULT_SETTLEMENT_HOLD, Constants.MIN_SETTLEMENT_HOLD);
        vm.prank(timelock);
        escrowFactory.setSettlementHold(Constants.MIN_SETTLEMENT_HOLD);
        // it should store the hold and emit {SettlementHoldUpdated}.
        assertEq(escrowFactory.settlementHold(), Constants.MIN_SETTLEMENT_HOLD);
        vm.prank(timelock);
        escrowFactory.setSettlementHold(Constants.MAX_SETTLEMENT_HOLD);
        assertEq(escrowFactory.settlementHold(), Constants.MAX_SETTLEMENT_HOLD);
    }

    /// @dev Traceability: test_SetSettlementHold_OnlyAffectsNewEscrows (D133).
    function test_WhenHoldWithinBounds_OpenEscrowsKeepTheirHold() external {
        address open = _create(_voucher());
        vm.prank(timelock);
        escrowFactory.setSettlementHold(10 days);

        Voucher memory v = _voucher();
        v.escrowId = keccak256("deal-2");
        address next = _create(v);

        // it should not change open escrows.
        assertEq(MockEscrowImplementation(open).settlementHold(), Constants.DEFAULT_SETTLEMENT_HOLD);
        assertEq(MockEscrowImplementation(next).settlementHold(), 10 days);
    }
}
