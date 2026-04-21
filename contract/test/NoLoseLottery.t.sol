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

    // ─── Helpers ────────────────────────────────────────────────────────────────

    function _mintAndApprove(address user, uint256 amount) internal {
        usdc.mint(user, amount);
        vm.prank(user);
        usdc.approve(address(lottery), amount);
    }

    // ─── Deposit tests ───────────────────────────────────────────────────────────

    function test_Deposit_UpdatesBalance() public {
        uint256 amount = 1000e6; // 1000 USDC
        _mintAndApprove(alice, amount);

        vm.prank(alice);
        lottery.deposit(amount);

        assertEq(lottery.deposits(alice), amount);
        assertEq(lottery.totalDeposited(), amount);
    }

    function test_Deposit_SendsUsdcToAave() public {
        uint256 amount = 500e6;
        _mintAndApprove(alice, amount);

        vm.prank(alice);
        lottery.deposit(amount);

        // Lottery holds aUSDC, not raw USDC
        assertEq(usdc.balanceOf(address(lottery)), 0);
        assertEq(aUsdc.balanceOf(address(lottery)), amount);
    }

    function test_Deposit_AddsToDepositors() public {
        _mintAndApprove(alice, 100e6);
        vm.prank(alice);
        lottery.deposit(100e6);

        assertEq(lottery.depositors(0), alice);
    }

    function test_Deposit_DoesNotDuplicateDepositor() public {
        _mintAndApprove(alice, 200e6);
        vm.prank(alice);
        lottery.deposit(100e6);
        vm.prank(alice);
        lottery.deposit(100e6);

        // depositors array should have exactly 1 entry
        assertEq(lottery.deposits(alice), 200e6);
        // Try accessing index 1; it should revert (array length = 1)
        vm.expectRevert();
        lottery.depositors(1);
    }

    function test_Deposit_EmitsEvent() public {
        uint256 amount = 100e6;
        _mintAndApprove(alice, amount);

        vm.expectEmit(true, false, false, true);
        emit NoLoseLottery.Deposited(alice, amount);

        vm.prank(alice);
        lottery.deposit(amount);
    }

    function test_Deposit_RevertsOnZero() public {
        vm.prank(alice);
        vm.expectRevert();
        lottery.deposit(0);
    }
}
