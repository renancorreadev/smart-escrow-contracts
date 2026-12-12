// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";

import {BrlToken} from "../../../src/BrlToken.sol";
import {BrlToken_Base_Test} from "../../integration/concrete/brl-token/BrlToken.Base.t.sol";

/// @title Handler for the BrlToken invariants
/// @notice Mints and burns from several registered escrows and tries every forbidden route: transfer, transferFrom,
/// approve, and mint or burn by an unregistered account. Ghost variables keep the expected balances.
contract BrlTokenHandler is Test {
    BrlToken internal immutable BRL;
    address internal immutable OUTSIDER;

    address[] public escrows;
    mapping(address escrow => uint256 balance) public ghostBalance;
    uint256 public ghostMinted;
    uint256 public ghostBurned;
    /// @dev Set when a forbidden call succeeds. A revert inside the handler would be swallowed, because the invariant
    /// profile runs with fail_on_revert = false; the invariant checks this flag instead.
    bool public ghostForbiddenAccepted;

    constructor(BrlToken brl, address[] memory registeredEscrows, address outsider) {
        BRL = brl;
        escrows = registeredEscrows;
        OUTSIDER = outsider;
    }

    function mint(uint256 escrowIndex, uint256 amount) external {
        address escrow = _escrow(escrowIndex);
        amount = bound(amount, 1, 1e18);
        vm.prank(escrow);
        BRL.mint(amount);
        ghostBalance[escrow] += amount;
        ghostMinted += amount;
    }

    function burn(uint256 escrowIndex, uint256 amount) external {
        address escrow = _escrow(escrowIndex);
        amount = bound(amount, 0, ghostBalance[escrow]);
        vm.prank(escrow);
        BRL.burn(amount);
        ghostBalance[escrow] -= amount;
        ghostBurned += amount;
    }

    /// @dev Any call here must revert; a success sets ghostForbiddenAccepted.
    function tryForbidden(uint256 escrowIndex, uint256 amount, uint8 mode) external {
        address escrow = _escrow(escrowIndex);
        mode = uint8(bound(mode, 0, 4));
        bool ok;
        if (mode == 0) {
            vm.prank(escrow);
            try BRL.transfer(OUTSIDER, amount) {
                ok = true;
            } catch {}
        } else if (mode == 1) {
            vm.prank(OUTSIDER);
            try BRL.transferFrom(escrow, OUTSIDER, amount) {
                ok = true;
            } catch {}
        } else if (mode == 2) {
            vm.prank(escrow);
            try BRL.approve(OUTSIDER, amount) {
                ok = true;
            } catch {}
        } else if (mode == 3) {
            vm.prank(OUTSIDER);
            try BRL.mint(bound(amount, 1, 1e18)) {
                ok = true;
            } catch {}
        } else {
            vm.prank(escrow);
            try BRL.burn(ghostBalance[escrow] + bound(amount, 1, 1e18)) {
                ok = true;
            } catch {}
        }
        if (ok) ghostForbiddenAccepted = true;
    }

    function escrowCount() external view returns (uint256) {
        return escrows.length;
    }

    function _escrow(uint256 index) private view returns (address) {
        return escrows[bound(index, 0, escrows.length - 1)];
    }
}

/// @title BrlToken invariants (I-C14)
/// @notice BRL exists only inside registered escrows, never circulates, and the supply is exactly minted minus burned.
/// The one-mint-per-deal rule (I-C15) belongs to Escrow.fundPayment and is checked in the core invariants (#10).
contract BrlToken_Invariant_Test is BrlToken_Base_Test {
    BrlTokenHandler internal handler;
    address internal outsider;

    function setUp() public override {
        BrlToken_Base_Test.setUp();
        outsider = makeAddr("outsider");

        address[] memory escrows = new address[](3);
        escrows[0] = escrow;
        escrows[1] = makeAddr("escrow2");
        escrows[2] = makeAddr("escrow3");
        factory.setEscrow(escrows[1], true);
        factory.setEscrow(escrows[2], true);

        handler = new BrlTokenHandler(brl, escrows, outsider);
        targetContract(address(handler));
    }

    /// @dev I-C14: totalSupply is the sum of the escrow balances, each one equal to what it minted minus what it
    /// burned.
    function invariant_SupplyEqualsSumOfEscrowBalances() external view {
        uint256 sum;
        uint256 n = handler.escrowCount();
        for (uint256 i; i < n; ++i) {
            address account = handler.escrows(i);
            assertEq(brl.balanceOf(account), handler.ghostBalance(account), "escrow balance");
            sum += brl.balanceOf(account);
        }
        assertEq(brl.totalSupply(), sum, "supply equals the sum of escrow balances");
        assertEq(brl.totalSupply(), handler.ghostMinted() - handler.ghostBurned(), "supply equals minted minus burned");
    }

    /// @dev I-C14: no account outside the registered escrows ever holds BRL or an allowance.
    function invariant_OutsidersNeverHoldBrl() external view {
        assertEq(brl.balanceOf(outsider), 0, "outsider balance");
        assertEq(brl.balanceOf(address(handler)), 0, "handler balance");
        assertEq(brl.allowance(escrow, outsider), 0, "allowance");
    }

    /// @dev Transfers, approvals, mints by outsiders and burns above the balance are always rejected.
    function invariant_ForbiddenRoutesAlwaysRejected() external view {
        assertFalse(handler.ghostForbiddenAccepted(), "a forbidden call succeeded");
    }
}
