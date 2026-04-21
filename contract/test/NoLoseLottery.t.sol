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

    // ─── VRF fulfillment tests ──────────────────────────────────────────────────

    // Helper: advance to draw time, trigger automation, return requestId
    function _triggerDraw() internal returns (uint256 requestId) {
        vm.warp(block.timestamp + 7 days + 1);
        lottery.performUpkeep("");
        return lottery.pendingRequestId();
    }

    // Helper: simulate VRF callback with a chosen random word
    function _fulfillDraw(uint256 requestId, uint256 randomWord) internal {
        uint256[] memory words = new uint256[](1);
        words[0] = randomWord;
        vrfCoordinator.fulfillRandomWords(address(lottery), requestId, words);
    }

    function test_FulfillRandomWords_SendsPrizeToWinner() public {
        // Alice deposits 1000 USDC, wait for yield to accrue
        _mintAndApprove(alice, 1000e6);
        vm.prank(alice);
        lottery.deposit(1000e6);

        vm.warp(block.timestamp + 1 days);

        // Simulate 10 USDC yield
        usdc.mint(address(aavePool), 10e6);
        aavePool.addYield(address(lottery), 10e6);

        uint256 requestId = _triggerDraw();
        _fulfillDraw(requestId, 0); // any random word — alice is only depositor

        assertEq(usdc.balanceOf(alice), 10e6);
    }

    function test_FulfillRandomWords_ResetsPendingRequestId() public {
        _mintAndApprove(alice, 100e6);
        vm.prank(alice);
        lottery.deposit(100e6);

        vm.warp(block.timestamp + 1 days);

        uint256 requestId = _triggerDraw();
        _fulfillDraw(requestId, 0);

        assertEq(lottery.pendingRequestId(), 0);
    }

    function test_FulfillRandomWords_UpdatesLastDrawTimestamp() public {
        _mintAndApprove(alice, 100e6);
        vm.prank(alice);
        lottery.deposit(100e6);

        vm.warp(block.timestamp + 7 days + 1);
        uint256 drawTime = block.timestamp;
        lottery.performUpkeep("");
        uint256 requestId = lottery.pendingRequestId();
        _fulfillDraw(requestId, 0);

        assertEq(lottery.lastDrawTimestamp(), drawTime);
    }

    function test_FulfillRandomWords_ResetsTickets() public {
        _mintAndApprove(alice, 1000e6);
        vm.prank(alice);
        lottery.deposit(1000e6);

        vm.warp(block.timestamp + 1 days);

        uint256 requestId = _triggerDraw();
        _fulfillDraw(requestId, 0);

        assertEq(lottery.pendingTickets(alice), 0);
        assertEq(lottery.ticketSnapshot(alice), 0);
        assertEq(lottery.accumulatedTicketsPerUSDC(), 0);
    }

    function test_FulfillRandomWords_WinnerProportionalToDeposit() public {
        // Alice has 1 USDC, Bob has 9 USDC — Bob should win ~90% of the time.
        // We test deterministically: pick a random word that maps to Bob's range.
        _mintAndApprove(alice, 1e6);
        _mintAndApprove(bob, 9e6);

        vm.prank(alice);
        lottery.deposit(1e6);
        vm.prank(bob);
        lottery.deposit(9e6);

        vm.warp(block.timestamp + 1 days);

        usdc.mint(address(aavePool), 100e6);
        aavePool.addYield(address(lottery), 100e6);

        uint256 requestId = _triggerDraw();

        // Elapsed since deposit = 1 day + 7 days + 1 sec = 691201 seconds.
        // totalTickets = (alice: 1e6 * 691201) + (bob: 9e6 * 691201) = 10e6 * 691201
        // Contract picks: winnerTicket = randomWord % totalTickets
        // Alice's range: [0, 1e6 * 691201)
        // Bob's range:   [1e6 * 691201, 10e6 * 691201)
        // Choose 5e6 * 691201 — middle of Bob's range (< totalTickets so % is a no-op).
        _fulfillDraw(requestId, 5e6 * 691201);

        // Bob gets the prize
        assertGt(usdc.balanceOf(bob), 0);
        assertEq(usdc.balanceOf(alice), 0);
    }

    function test_FulfillRandomWords_EmitsDrawCompleted() public {
        _mintAndApprove(alice, 100e6);
        vm.prank(alice);
        lottery.deposit(100e6);

        vm.warp(block.timestamp + 1 days);
        usdc.mint(address(aavePool), 5e6);
        aavePool.addYield(address(lottery), 5e6);

        uint256 requestId = _triggerDraw();

        vm.expectEmit(true, true, false, true);
        emit NoLoseLottery.DrawCompleted(requestId, alice, 5e6);

        _fulfillDraw(requestId, 0);
    }

    // ─── Edge case tests ────────────────────────────────────────────────────────

    function test_Draw_SkippedWhenNoDepositors() public {
        vm.warp(block.timestamp + 7 days + 1);
        lottery.performUpkeep("");
        uint256 requestId = lottery.pendingRequestId();

        uint256[] memory words = new uint256[](1);
        words[0] = 0;

        vm.expectEmit(true, false, false, false);
        emit NoLoseLottery.DrawSkipped(requestId);

        vrfCoordinator.fulfillRandomWords(address(lottery), requestId, words);

        // Timestamp still advances so next draw can be scheduled
        assertEq(lottery.lastDrawTimestamp(), block.timestamp);
        assertEq(lottery.pendingRequestId(), 0);
    }

    function test_Draw_NoPrizeWhenNoYield() public {
        _mintAndApprove(alice, 100e6);
        vm.prank(alice);
        lottery.deposit(100e6);

        vm.warp(block.timestamp + 1 days);
        uint256 requestId = _triggerDraw();

        // No yield added — prize should be 0, DrawCompleted not emitted
        vm.recordLogs();
        _fulfillDraw(requestId, 0);

        // Only check that alice didn't receive unexpected funds
        assertEq(usdc.balanceOf(alice), 0);
    }

    function test_Draw_PrizeAccumulatesIfSkipped() public {
        // First draw with no depositors — prize not awarded
        usdc.mint(address(aavePool), 50e6);
        aavePool.addYield(address(lottery), 50e6);

        vm.warp(block.timestamp + 7 days + 1);
        lottery.performUpkeep("");
        uint256 requestId = lottery.pendingRequestId();
        uint256[] memory words = new uint256[](1);
        words[0] = 0;
        vrfCoordinator.fulfillRandomWords(address(lottery), requestId, words);

        // Second draw: alice deposits, prize pool still contains the 50 USDC yield
        _mintAndApprove(alice, 100e6);
        vm.prank(alice);
        lottery.deposit(100e6);

        vm.warp(block.timestamp + 7 days + 1);
        requestId = _triggerDraw();
        _fulfillDraw(requestId, 0);

        assertEq(usdc.balanceOf(alice), 50e6);
    }

    function test_MultipleDepositors_SwapAndPopIntegrity() public {
        address carol = makeAddr("carol");

        _mintAndApprove(alice, 100e6);
        _mintAndApprove(bob, 100e6);
        usdc.mint(carol, 100e6);
        vm.prank(carol);
        usdc.approve(address(lottery), 100e6);

        vm.prank(alice); lottery.deposit(100e6);
        vm.prank(bob);   lottery.deposit(100e6);
        vm.prank(carol); lottery.deposit(100e6);

        // Remove middle depositor (bob)
        vm.prank(bob);
        lottery.withdraw(100e6);

        // Remaining depositors: alice and carol (order may vary due to swap-and-pop)
        address d0 = lottery.depositors(0);
        address d1 = lottery.depositors(1);
        assertTrue((d0 == alice || d0 == carol) && (d1 == alice || d1 == carol));
        assertTrue(d0 != d1);

        // Array length must be 2
        vm.expectRevert();
        lottery.depositors(2);
    }

    function test_Fuzz_DepositWithdraw(uint96 amount) public {
        vm.assume(amount > 0);
        usdc.mint(alice, amount);
        vm.prank(alice);
        usdc.approve(address(lottery), amount);

        vm.prank(alice);
        lottery.deposit(amount);

        vm.prank(alice);
        lottery.withdraw(amount);

        assertEq(usdc.balanceOf(alice), amount);
        assertEq(lottery.totalDeposited(), 0);
    }
}
