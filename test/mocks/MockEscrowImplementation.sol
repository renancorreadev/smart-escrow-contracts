// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";

import {IReceivableNFT} from "../../src/interfaces/IReceivableNFT.sol";
import {Voucher} from "../../src/types/EscrowTypes.sol";

/// @title Test Escrow implementation
/// @notice Implements only what the EscrowFactory relies on: `FACTORY()` and `VERSION()` for createGroup (PROP-36,
/// PROP-37) and `initialize(v, fee, hold)`, which stores the snapshot and mints the receivable to the seller, as the
/// real Escrow will. Lets the factory be tested before the Escrow (#8).
contract MockEscrowImplementation is Initializable {
    error NotFactory(address caller);

    address public immutable FACTORY;
    IReceivableNFT public immutable RECEIVABLE_NFT;
    uint16 public immutable VERSION;

    bytes32 public escrowId;
    address public buyer;
    address public seller;
    address public arbiter;
    uint16 public feeBps;
    uint32 public settlementHold;
    uint64 public deadline;
    uint256 public paymentAmount;
    bool public isReceivableTransferLocked;

    constructor(address factory, address receivableNft, uint16 version) {
        FACTORY = factory;
        RECEIVABLE_NFT = IReceivableNFT(receivableNft);
        VERSION = version;
        _disableInitializers();
    }

    function initialize(Voucher calldata v, uint16 feeBpsSnapshot, uint32 settlementHoldSnapshot) external initializer {
        if (msg.sender != FACTORY) revert NotFactory(msg.sender);
        escrowId = v.escrowId;
        buyer = v.buyer;
        seller = v.seller;
        arbiter = v.arbiter;
        feeBps = feeBpsSnapshot;
        settlementHold = settlementHoldSnapshot;
        deadline = v.deadline;
        paymentAmount = v.paymentAmount;
        RECEIVABLE_NFT.mint(v.seller);
    }
}
