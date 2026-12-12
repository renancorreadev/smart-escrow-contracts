// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.39;

import {AccessManager} from "@openzeppelin/contracts/access/manager/AccessManager.sol";
import {Test} from "forge-std/Test.sol";

import {Constants} from "../../src/libraries/Constants.sol";
import {MockEscrowFactory} from "../mocks/MockEscrowFactory.sol";

/// @title Base dos testes do Smart Escrow
/// @notice Contas com nome, AccessManager com o Timelock como admin, factory de teste e helpers de papel, valor e
/// tempo. Todo teste de contrato herda daqui.
abstract contract BaseTest is Test {
    AccessManager internal accessManager;
    MockEscrowFactory internal factory;

    // Governanca (D8, D9, D41)
    address internal timelock;
    address internal safe;
    // Signer da plataforma no HSM: uma chave por papel em producao (ADR 0003); aqui uma conta so
    address internal platformSigner;
    // Partes (smart accounts em producao; EOAs no laboratorio ate o M5)
    address internal buyer;
    address internal seller;
    address internal arbiter;
    address internal stranger;

    function setUp() public virtual {
        timelock = makeAddr("timelock");
        safe = makeAddr("safe");
        platformSigner = makeAddr("platformSigner");
        buyer = makeAddr("buyer");
        seller = makeAddr("seller");
        arbiter = makeAddr("arbiter");
        stranger = makeAddr("stranger");

        accessManager = new AccessManager(timelock);
        vm.label(address(accessManager), "AccessManager");
        factory = new MockEscrowFactory();
        vm.label(address(factory), "MockEscrowFactory");
    }

    /// @dev Concede `role` a `account` sem atraso de execucao, como o Timelock faria.
    function _grantRole(uint64 role, address account) internal {
        vm.prank(timelock);
        accessManager.grantRole(role, account, 0);
    }

    /// @dev Liga uma funcao `restricted` de `target` ao papel `role`, como o DeploymentBootstrap fara (D96).
    function _setFunctionRole(address target, bytes4 selector, uint64 role) internal {
        bytes4[] memory selectors = new bytes4[](1);
        selectors[0] = selector;
        vm.prank(timelock);
        accessManager.setTargetFunctionRole(target, selectors, role);
    }

    /// @dev Valor em BRL (6 casas) a partir de reais inteiros.
    function _brl(uint256 reais) internal pure returns (uint256) {
        return reais * 10 ** Constants.BRL_DECIMALS;
    }

    /// @dev Avanca o relogio em `seconds_`.
    function _skip(uint256 seconds_) internal {
        vm.warp(vm.getBlockTimestamp() + seconds_);
    }
}
