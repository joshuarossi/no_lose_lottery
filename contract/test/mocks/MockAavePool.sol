// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {MockAToken} from "./MockAToken.sol";

contract MockAavePool {
    IERC20 public usdc;
    MockAToken public aToken;

    constructor(address _usdc, address _aToken) {
        usdc = IERC20(_usdc);
        aToken = MockAToken(_aToken);
    }

    /// @dev Pulls USDC from caller, mints aUSDC 1:1 to onBehalfOf.
    function supply(address, uint256 amount, address onBehalfOf, uint16) external {
        usdc.transferFrom(msg.sender, address(this), amount);
        aToken.mint(onBehalfOf, amount);
    }

    /// @dev Burns aUSDC from caller, sends USDC to `to`.
    function withdraw(address, uint256 amount, address to) external returns (uint256) {
        aToken.burn(msg.sender, amount);
        usdc.transfer(to, amount);
        return amount;
    }

    /// @dev Simulates Aave yield: mints extra aUSDC to `recipient` without
    ///      requiring a matching USDC deposit. Caller must first fund this
    ///      contract with the equivalent USDC so withdrawals can be covered.
    function addYield(address recipient, uint256 amount) external {
        aToken.mint(recipient, amount);
    }
}
