// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";

/// @title Fee-on-transfer ERC-20
/// @notice Burns `feeBps` of every transfer between accounts: the receiver gets less than the amount sent (T26).
contract MockFeeOnTransferToken is ERC20 {
    uint256 public immutable FEE_BPS;

    constructor(uint256 feeBps) ERC20("Fee Token", "FEE") {
        FEE_BPS = feeBps;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function _update(address from, address to, uint256 value) internal override {
        if (from != address(0) && to != address(0)) {
            uint256 fee = value * FEE_BPS / 10_000;
            super._update(from, address(0), fee);
            value -= fee;
        }
        super._update(from, to, value);
    }
}

/// @title ERC-20 with a blocklist
/// @notice Any transfer from or to a blocked account reverts, like a regulated or sanctioned token (D99, D105).
contract MockBlocklistToken is ERC20 {
    error Blocked(address account);

    mapping(address account => bool blocked) public isBlocked;

    constructor() ERC20("Blocklist Token", "BLK") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function setBlocked(address account, bool blocked) external {
        isBlocked[account] = blocked;
    }

    function _update(address from, address to, uint256 value) internal override {
        if (isBlocked[from]) revert Blocked(from);
        if (isBlocked[to]) revert Blocked(to);
        super._update(from, to, value);
    }
}

/// @title ERC-721 that lies about transfers
/// @notice `transferFrom` succeeds without moving the token, so only an ownerOf check catches it (D98).
contract MockLyingNft is ERC721 {
    constructor() ERC721("Lying NFT", "LIE") {}

    function mint(address to, uint256 tokenId) external {
        _mint(to, tokenId);
    }

    function transferFrom(address, address, uint256) public pure override {}
}

/// @title Reentrant ERC-20
/// @notice On every transfer between accounts it calls `target` with `data` and records whether that nested call
/// succeeded, so tests can check that the escrow's guard rejected it.
contract MockReentrantToken is ERC20 {
    address public target;
    bytes public data;
    bool public reentered;
    bool public nestedSucceeded;
    bytes public nestedRevertData;

    constructor() ERC20("Reentrant Token", "REE") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function setReentry(address target_, bytes calldata data_) external {
        target = target_;
        data = data_;
    }

    function _update(address from, address to, uint256 value) internal override {
        super._update(from, to, value);
        if (target != address(0) && from != address(0) && to != address(0) && !reentered) {
            reentered = true;
            // slither-disable-next-line low-level-calls
            (bool ok, bytes memory ret) = target.call(data);
            nestedSucceeded = ok;
            nestedRevertData = ret;
        }
    }
}
