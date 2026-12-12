// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

/// @title Test deal
/// @notice Implements only what the ReceivableNFT reads from the escrow: the deal id and the transfer lock (D60,
/// PROP-38).
/// @dev Tests use `vm.prank(address(mockEscrow))` to call the satellites as if they were the deal.
contract MockEscrow {
    bytes32 public escrowId;
    bool public isReceivableTransferLocked;

    constructor(bytes32 id) {
        escrowId = id;
    }

    function setReceivableTransferLocked(bool locked) external {
        isReceivableTransferLocked = locked;
    }
}
