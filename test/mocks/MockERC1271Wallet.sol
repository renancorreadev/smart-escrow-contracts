// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {IERC1271} from "@openzeppelin/contracts/interfaces/IERC1271.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";

/// @title ERC-1271 test wallet
/// @notice Stands for a party's smart account: a signature is valid when it recovers the wallet's owner key. Until M5
/// the real accounts (passkey P-256) are not deployed; the factory only sees ERC-1271.
contract MockERC1271Wallet is IERC1271 {
    address public immutable OWNER;

    constructor(address owner) {
        OWNER = owner;
    }

    function isValidSignature(bytes32 hash, bytes calldata signature) external view virtual returns (bytes4) {
        (address recovered, ECDSA.RecoverError err,) = ECDSA.tryRecover(hash, signature);
        return err == ECDSA.RecoverError.NoError && recovered == OWNER ? IERC1271.isValidSignature.selector : bytes4(0);
    }
}

/// @title Reentrant ERC-1271 wallet
/// @notice Inside `isValidSignature` it calls back into the factory with `target`/`data`. It approves the signature
/// only if that nested call FAILED, so a test passes only when the reentry has no effect. Not declared `view` on
/// purpose: it stands for an account that tries to change state while being asked for a signature.
contract ReentrantERC1271Wallet {
    address public target;
    bytes public data;

    function setReentry(address target_, bytes calldata data_) external {
        target = target_;
        data = data_;
    }

    function isValidSignature(bytes32, bytes calldata) external returns (bytes4) {
        // slither-disable-next-line low-level-calls
        (bool reentered,) = target.call(data);
        return reentered ? bytes4(0) : IERC1271.isValidSignature.selector;
    }
}
