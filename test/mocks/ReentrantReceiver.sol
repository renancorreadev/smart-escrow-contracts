// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";

/// @title Reentrant ERC-721 receiver
/// @notice Stands for a malicious smart account: inside `onERC721Received` it tries to pass the token on to `target`
/// and records whether that nested transfer succeeded and the revert data it got.
contract ReentrantReceiver is IERC721Receiver {
    address public target;
    bool public reentered;
    bool public nestedSucceeded;
    bytes public nestedRevertData;

    function setTarget(address target_) external {
        target = target_;
    }

    function onERC721Received(address, address, uint256 tokenId, bytes calldata) external returns (bytes4) {
        reentered = true;
        try IERC721(msg.sender).safeTransferFrom(address(this), target, tokenId) {
            nestedSucceeded = true;
        } catch (bytes memory reason) {
            nestedRevertData = reason;
        }
        return IERC721Receiver.onERC721Received.selector;
    }
}
