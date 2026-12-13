// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

/// @title Test KYC registry
/// @notice Only `isVerified`, set directly by the test: lets symbolic tests make the KYC of an account a free boolean.
contract MockIdentityRegistry {
    mapping(address account => bool verified) public isVerified;

    function setVerified(address account, bool verified) external {
        isVerified[account] = verified;
    }
}
