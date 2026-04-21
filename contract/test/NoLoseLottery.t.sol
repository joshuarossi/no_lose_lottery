// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {NoLoseLottery} from "../src/NoLoseLottery.sol";
import {MockUSDC} from "./mocks/MockUSDC.sol";
import {MockAToken} from "./mocks/MockAToken.sol";
import {MockAavePool} from "./mocks/MockAavePool.sol";
import {MockVRFCoordinator} from "./mocks/MockVRFCoordinator.sol";

contract NoLoseLotteryTest is Test {
    NoLoseLottery lottery;
    MockUSDC usdc;
    MockAToken aUsdc;
    MockAavePool aavePool;
    MockVRFCoordinator vrfCoordinator;

    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    bytes32 constant KEY_HASH = bytes32(uint256(1));
    uint256 constant SUB_ID = 1;

    function setUp() public {
        usdc = new MockUSDC();
        aUsdc = new MockAToken();
        aavePool = new MockAavePool(address(usdc), address(aUsdc));
        vrfCoordinator = new MockVRFCoordinator();

        lottery = new NoLoseLottery(
            address(vrfCoordinator),
            KEY_HASH,
            SUB_ID,
            address(usdc),
            address(aUsdc),
            address(aavePool)
        );
    }

    function test_Constructor_SetsImmutables() public view {
        assertEq(address(lottery.usdc()), address(usdc));
        assertEq(address(lottery.aUsdc()), address(aUsdc));
        assertEq(address(lottery.aavePool()), address(aavePool));
        assertEq(lottery.keyHash(), KEY_HASH);
        assertEq(lottery.subscriptionId(), SUB_ID);
        // VRFConsumerBaseV2Plus inherits ConfirmedOwner, which sets owner = msg.sender (the deployer).
        // In tests the deployer is the test contract itself (address(this)).
        assertEq(lottery.owner(), address(this));
        assertEq(lottery.totalDeposited(), 0);
    }

    function test_Constructor_SetsDrawTimestamp() public view {
        assertEq(lottery.lastDrawTimestamp(), block.timestamp);
    }
}
