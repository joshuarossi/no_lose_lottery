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

    // ─── Withdraw tests ─────────────────────────────────────────────────────────

    function test_Withdraw_ReturnsUsdcToUser() public {
        uint256 amount = 500e6;
        _mintAndApprove(alice, amount);
        vm.prank(alice);
        lottery.deposit(amount);

        vm.prank(alice);
        lottery.withdraw(amount);

        assertEq(usdc.balanceOf(alice), amount);
        assertEq(lottery.deposits(alice), 0);
        assertEq(lottery.totalDeposited(), 0);
    }

    function test_Withdraw_Partial_KeepsRemainder() public {
        _mintAndApprove(alice, 500e6);
        vm.prank(alice);
        lottery.deposit(500e6);

        vm.prank(alice);
        lottery.withdraw(200e6);

        assertEq(lottery.deposits(alice), 300e6);
        assertEq(lottery.totalDeposited(), 300e6);
        assertEq(usdc.balanceOf(alice), 200e6);
    }

    function test_Withdraw_ForfeitsAllTickets() public {
        _mintAndApprove(alice, 1000e6);
        vm.prank(alice);
        lottery.deposit(1000e6);

        // Advance time so alice accumulates tickets
        vm.warp(block.timestamp + 1 days);

        // Partial withdraw — all tickets forfeited
        vm.prank(alice);
        lottery.withdraw(100e6);

        assertEq(lottery.pendingTickets(alice), 0);
        // Snapshot must equal current accumulator so future accrual starts from zero
        assertEq(lottery.ticketSnapshot(alice), lottery.accumulatedTicketsPerUSDC());
    }

    function test_Withdraw_Full_RemovesFromDepositors() public {
        _mintAndApprove(alice, 100e6);
        vm.prank(alice);
        lottery.deposit(100e6);

        vm.prank(alice);
        lottery.withdraw(100e6);

        vm.expectRevert();
        lottery.depositors(0);
    }

    function test_Withdraw_RevertsOnInsufficientBalance() public {
        _mintAndApprove(alice, 100e6);
        vm.prank(alice);
        lottery.deposit(100e6);

        vm.prank(alice);
        vm.expectRevert();
        lottery.withdraw(200e6);
    }

    function test_Withdraw_EmitsEvent() public {
        _mintAndApprove(alice, 100e6);
        vm.prank(alice);
        lottery.deposit(100e6);

        vm.expectEmit(true, false, false, true);
        emit NoLoseLottery.Withdrawn(alice, 100e6);

        vm.prank(alice);
        lottery.withdraw(100e6);
    }

    // ─── View function tests ────────────────────────────────────────────────────

    function test_GetUserTickets_ProportionalToTime() public {
        _mintAndApprove(alice, 1000e6);
        vm.prank(alice);
        lottery.deposit(1000e6);

        // Zero tickets immediately after deposit
        assertEq(lottery.getUserTickets(alice), 0);

        // Advance 1 hour
        vm.warp(block.timestamp + 1 hours);

        // 1000 USDC × 3600 seconds = 3_600_000_000_000 ticket units
        // Formula: elapsed * PRECISION * deposits / PRECISION = elapsed * deposits
        uint256 expected = 3600 * 1000e6;
        assertEq(lottery.getUserTickets(alice), expected);
    }

    function test_GetTotalTickets_SumsAllDepositors() public {
        _mintAndApprove(alice, 1000e6);
        _mintAndApprove(bob, 2000e6);

        vm.prank(alice);
        lottery.deposit(1000e6);
        vm.prank(bob);
        lottery.deposit(2000e6);

        vm.warp(block.timestamp + 1 hours);

        uint256 aliceTickets = lottery.getUserTickets(alice);
        uint256 bobTickets = lottery.getUserTickets(bob);
        assertEq(lottery.getTotalTickets(), aliceTickets + bobTickets);
    }

    function test_GetPrizePool_ReturnsYieldOnly() public {
        _mintAndApprove(alice, 1000e6);
        vm.prank(alice);
        lottery.deposit(1000e6);

        // No yield yet
        assertEq(lottery.getPrizePool(), 0);

        // Simulate 50 USDC yield: fund the pool contract with USDC so
        // withdraw can cover it, then mint aUSDC to lottery
        usdc.mint(address(aavePool), 50e6);
        aavePool.addYield(address(lottery), 50e6);

        assertEq(lottery.getPrizePool(), 50e6);
    }

    function test_GetUserTickets_ZeroAfterWithdraw() public {
        _mintAndApprove(alice, 500e6);
        vm.prank(alice);
        lottery.deposit(500e6);

        vm.warp(block.timestamp + 12 hours);

        vm.prank(alice);
        lottery.withdraw(100e6); // partial — forfeits all tickets

        assertEq(lottery.getUserTickets(alice), 0);
    }

    // ─── Chainlink Automation tests ─────────────────────────────────────────────

    function test_CheckUpkeep_FalseBeforeInterval() public view {
        (bool needed,) = lottery.checkUpkeep("");
        assertFalse(needed);
    }

    function test_CheckUpkeep_TrueAfterInterval() public {
        vm.warp(block.timestamp + 7 days + 1);
        (bool needed,) = lottery.checkUpkeep("");
        assertTrue(needed);
    }

    function test_CheckUpkeep_FalseWhenDrawPending() public {
        vm.warp(block.timestamp + 7 days + 1);
        lottery.performUpkeep("");
        (bool needed,) = lottery.checkUpkeep("");
        assertFalse(needed);
    }

    function test_PerformUpkeep_RequestsVRF() public {
        vm.warp(block.timestamp + 7 days + 1);

        vm.expectEmit(false, false, false, false);
        emit NoLoseLottery.DrawRequested(1);

        lottery.performUpkeep("");

        assertEq(lottery.pendingRequestId(), 1);
    }

    function test_PerformUpkeep_RevertsIfTooEarly() public {
        vm.expectRevert();
        lottery.performUpkeep("");
    }

    function test_PerformUpkeep_RevertsIfDrawAlreadyPending() public {
        vm.warp(block.timestamp + 7 days + 1);
        lottery.performUpkeep("");

        vm.expectRevert();
        lottery.performUpkeep("");
    }
}
