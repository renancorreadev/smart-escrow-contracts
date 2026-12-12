// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IAccessManaged} from "@openzeppelin/contracts/access/manager/IAccessManaged.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {ERC1967Utils} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Utils.sol";
import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";

import {BrlToken} from "../../../src/BrlToken.sol";
import {IBrlToken} from "../../../src/interfaces/IBrlToken.sol";
import {Constants} from "../../../src/libraries/Constants.sol";
import {BrlToken_Base_Test} from "../../integration/concrete/brl-token/BrlToken.Base.t.sol";

/// @title BrlToken unit tests
/// @notice Deployment, metadata, upgrade authorization, storage layout and mint and burn amounts.
contract BrlToken_Unit_Test is BrlToken_Base_Test {
    /// @dev Namespace of ERC20Upgradeable (OpenZeppelin 5.x): `_balances` at offset 0, `_totalSupply` at offset 2.
    bytes32 internal constant ERC20_NAMESPACE_SLOT =
        keccak256(abi.encode(uint256(keccak256("openzeppelin.storage.ERC20")) - 1)) & ~bytes32(uint256(0xff));

    /* ---------------------------------------------------------------- deployment */

    function test_Constructor_SetsFactory() external view {
        assertEq(address(brl.FACTORY()), address(factory));
        assertEq(address(implementation.FACTORY()), address(factory));
    }

    function test_RevertWhen_ConstructorFactoryZero() external {
        vm.expectRevert(abi.encodeWithSelector(IBrlToken.InvalidAccount.selector, address(0)));
        new BrlToken(address(0));
    }

    function test_Initialize_SetsAuthority() external view {
        assertEq(brl.authority(), address(accessManager));
    }

    /// @dev D80, D83: name and symbol BRL, six decimals; nothing minted at deployment.
    function test_Initialize_SetsMetadata() external view {
        assertEq(brl.name(), "BRL");
        assertEq(brl.symbol(), "BRL");
        assertEq(brl.decimals(), 6);
        assertEq(brl.decimals(), Constants.BRL_DECIMALS);
        assertEq(brl.totalSupply(), 0);
    }

    function test_RevertWhen_InitializeWithZeroAccessManager() external {
        vm.expectRevert(abi.encodeWithSelector(IBrlToken.InvalidAccount.selector, address(0)));
        new ERC1967Proxy(address(implementation), abi.encodeCall(BrlToken.initialize, (address(0))));
    }

    /// @dev ADR 0002, T25: nobody can take over the implementation by initializing it.
    function test_RevertWhen_InitializeOnImplementation() external {
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        implementation.initialize(address(accessManager));
    }

    function test_RevertWhen_InitializeTwice() external {
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        brl.initialize(stranger);
    }

    /* ---------------------------------------------------------------- upgrade (D82) */

    function test_UpgradeToAndCall_ByTimelockKeepsBalances() external {
        vm.prank(escrow);
        brl.mint(amount);

        BrlToken newImplementation = new BrlToken(address(factory));
        vm.prank(timelock);
        brl.upgradeToAndCall(address(newImplementation), "");

        assertEq(vm.load(address(brl), ERC1967Utils.IMPLEMENTATION_SLOT), _toBytes32(address(newImplementation)));
        assertEq(brl.balanceOf(escrow), amount, "balance survives the upgrade");
        assertEq(brl.totalSupply(), amount, "supply survives the upgrade");
        assertEq(brl.name(), "BRL");
    }

    function test_RevertWhen_UpgradeByStranger() external {
        BrlToken newImplementation = new BrlToken(address(factory));
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, stranger));
        vm.prank(stranger);
        brl.upgradeToAndCall(address(newImplementation), "");
    }

    /// @dev A registered escrow mints, but never upgrades the token.
    function test_RevertWhen_UpgradeByEscrow() external {
        BrlToken newImplementation = new BrlToken(address(factory));
        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, escrow));
        vm.prank(escrow);
        brl.upgradeToAndCall(address(newImplementation), "");
    }

    /* ---------------------------------------------------------------- escrow registry */

    /// @dev Each escrow mints to and burns from its own balance only: another escrow's BRL is out of reach.
    function test_EscrowsAreIsolated() external {
        address otherEscrow = makeAddr("otherEscrow");
        factory.setEscrow(otherEscrow, true);

        vm.prank(escrow);
        brl.mint(amount);
        vm.prank(otherEscrow);
        brl.mint(_brl(10));

        vm.prank(otherEscrow);
        vm.expectRevert();
        brl.burn(_brl(11));

        assertEq(brl.balanceOf(escrow), amount);
        assertEq(brl.balanceOf(otherEscrow), _brl(10));
        assertEq(brl.totalSupply(), amount + _brl(10));
    }

    /// @dev If the predicted FACTORY has no code, mint and burn fail closed (the empty return data cannot be decoded).
    function test_FactoryWithoutCode_MintFailsClosed() external {
        BrlToken orphan = BrlToken(
            address(
                new ERC1967Proxy(
                    address(new BrlToken(makeAddr("wrongFactory"))),
                    abi.encodeCall(BrlToken.initialize, (address(accessManager)))
                )
            )
        );
        vm.expectRevert();
        vm.prank(escrow);
        orphan.mint(amount);
    }

    /* ---------------------------------------------------------------- storage (ERC-7201) */

    /// @dev Balances and supply live in the ERC20Upgradeable namespace; the token adds no storage of its own.
    function test_Storage_UsesErc20Namespace() external {
        vm.prank(escrow);
        brl.mint(amount);

        bytes32 balanceSlot = keccak256(abi.encode(escrow, ERC20_NAMESPACE_SLOT));
        assertEq(uint256(vm.load(address(brl), balanceSlot)), amount);
        assertEq(uint256(vm.load(address(brl), bytes32(uint256(ERC20_NAMESPACE_SLOT) + 2))), amount);
    }

    /* ---------------------------------------------------------------- fuzz */

    /// @dev Any positive amount mints exactly; burning any part leaves exactly the rest.
    function testFuzz_MintThenBurn(uint256 minted, uint256 burned) external {
        minted = bound(minted, 1, type(uint128).max);
        burned = bound(burned, 0, minted);

        vm.startPrank(escrow);
        brl.mint(minted);
        brl.burn(burned);
        vm.stopPrank();

        assertEq(brl.balanceOf(escrow), minted - burned);
        assertEq(brl.totalSupply(), minted - burned);
    }

    /// @dev Any account not registered in the factory is rejected, whatever the amount.
    function testFuzz_RevertWhen_MintByNonEscrow(address caller, uint256 value) external {
        vm.assume(caller != escrow);
        vm.expectRevert(abi.encodeWithSelector(IBrlToken.NotEscrow.selector, caller));
        vm.prank(caller);
        brl.mint(value);
    }

    /// @dev No pair of accounts and no value makes transfer or transferFrom succeed.
    function testFuzz_RevertWhen_AnyTransfer(address from, address to, uint256 value) external {
        vm.prank(escrow);
        brl.mint(amount);

        vm.expectRevert(IBrlToken.TransferDisabled.selector);
        vm.prank(from);
        brl.transfer(to, value);

        vm.expectRevert(IBrlToken.TransferDisabled.selector);
        vm.prank(from);
        brl.transferFrom(escrow, to, value);
    }

    function _toBytes32(address account) private pure returns (bytes32) {
        return bytes32(uint256(uint160(account)));
    }
}
