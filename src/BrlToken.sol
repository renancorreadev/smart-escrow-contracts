// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {
    AccessManagedUpgradeable
} from "@openzeppelin/contracts-upgradeable/access/manager/AccessManagedUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {UUPSUpgradeable} from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import {ERC20Upgradeable} from "@openzeppelin/contracts-upgradeable/token/ERC20/ERC20Upgradeable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {IBrlToken} from "./interfaces/IBrlToken.sol";
import {IEscrowFactory} from "./interfaces/IEscrowFactory.sol";
import {Constants} from "./libraries/Constants.sol";

/// @title BRL receipt token
/// @notice Represents 1:1, inside each deal, the reais frozen in the pooled account (D75, D76, D80, D83). A registered
/// escrow mints to itself when the payment is funded and burns from its own balance when the deal ends. The token
/// never circulates: there is no transfer, no allowance and no permit.
/// @dev UUPS behind an ERC1967Proxy, administered through the AccessManager:
/// - `mint` and `burn` are not `restricted`: the caller must be an escrow registered in the factory (D82, PROP-14);
/// - `upgradeToAndCall` keeps the AccessManager default, ADMIN_ROLE, held by the Timelock (D82);
/// - no pause check: the pause is enforced by the escrow functions that mint and burn (fundPayment, settle, refund).
/// Every balance change ends in `_update`, which only accepts a mint (`from == 0`) or a burn (`to == 0`), so any route
/// to move tokens between accounts, including one a future library version might add, reverts with
/// `TransferDisabled` (I-C14).
/// @custom:security The backing is off-chain: the contract cannot see the bank. It guarantees only that a registered
/// escrow mints, to itself, and that the escrow mints once per deal (fundPayment, D78). That totalSupply equals the
/// frozen reais is checked by the bank reconciliation over the Transfer events (I-O13). A compromised factory could
/// register a rogue escrow and mint; the factory is upgraded only through the Timelock (T39).
contract BrlToken is Initializable, ERC20Upgradeable, AccessManagedUpgradeable, UUPSUpgradeable, IBrlToken {
    /// @notice Factory that registers the escrows allowed to mint and burn. Immutable in the implementation (PROP-22):
    /// changing it requires an upgrade through the Timelock.
    IEscrowFactory public immutable FACTORY;

    /// @dev Restricts mint and burn to escrows registered in the factory (D82).
    modifier onlyEscrow() {
        _checkEscrow();
        _;
    }

    /// @param factory Predicted address of the EscrowFactory proxy (deployment step n12).
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor(address factory) {
        if (factory == address(0)) revert InvalidAccount(factory);
        FACTORY = IEscrowFactory(factory);
        _disableInitializers();
    }

    /// @notice Initializes the proxy with its AccessManager, name and symbol `BRL` (D80).
    /// @param accessManager AccessManager that authorizes upgrades.
    function initialize(address accessManager) external initializer {
        if (accessManager == address(0)) revert InvalidAccount(accessManager);
        __ERC20_init(Constants.BRL_NAME, Constants.BRL_SYMBOL);
        __AccessManaged_init(accessManager);
    }

    /// @inheritdoc IBrlToken
    /// @dev The value rules (amount equal to the deal, one mint per deal) live in Escrow.fundPayment (D78). The only
    /// external call is `FACTORY.isEscrow`, a view function compiled to STATICCALL.
    function mint(uint256 amount) external onlyEscrow {
        if (amount == 0) revert InvalidAmount(amount);
        _mint(msg.sender, amount);
    }

    /// @inheritdoc IBrlToken
    /// @dev Burning more than the escrow holds reverts with ERC20InsufficientBalance.
    function burn(uint256 amount) external onlyEscrow {
        _burn(msg.sender, amount);
    }

    /// @notice Six decimals (D83): BRL 0.01 is 1e4 units.
    function decimals() public pure override returns (uint8) {
        return Constants.BRL_DECIMALS;
    }

    /// @notice Always reverts: BRL never circulates (D76).
    function transfer(address, uint256) public pure override(ERC20Upgradeable, IERC20) returns (bool) {
        revert TransferDisabled();
    }

    /// @notice Always reverts: BRL never circulates (D76).
    function transferFrom(address, address, uint256) public pure override(ERC20Upgradeable, IERC20) returns (bool) {
        revert TransferDisabled();
    }

    /// @notice Always reverts: there are no allowances (D76). Without allowances, transferFrom has nothing to spend.
    function approve(address, uint256) public pure override(ERC20Upgradeable, IERC20) returns (bool) {
        revert TransferDisabled();
    }

    /// @dev Single choke point of every balance change: only a mint or a burn passes (I-C14). transfer and
    /// transferFrom already revert above; this check also closes any route that reaches `_update` another way.
    function _update(address from, address to, uint256 value) internal override {
        if (from != address(0) && to != address(0)) revert TransferDisabled();
        super._update(from, to, value);
    }

    /// @dev Upgrades go through the AccessManager: by default `upgradeToAndCall` requires ADMIN_ROLE (the Timelock).
    function _authorizeUpgrade(address) internal override restricted {}

    function _checkEscrow() private view {
        if (!FACTORY.isEscrow(msg.sender)) revert NotEscrow(msg.sender);
    }
}
