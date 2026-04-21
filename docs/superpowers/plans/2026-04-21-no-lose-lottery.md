# No-Loss Lottery Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a prize-linked savings dApp where users deposit USDC, earn time-weighted lottery tickets, and a single weekly winner receives all Aave-generated yield — principal always fully returnable.

**Architecture:** A single `NoLoseLottery` Solidity contract manages USDC deposits, lends them on Aave v3, tracks tickets via a continuous time-weighted accumulator, and uses Chainlink VRF v2.5 + Automation for trustless weekly draws. A Next.js 14 frontend lets users deposit, withdraw, and view live pool stats.

**Tech Stack:** Solidity ^0.8.20, Foundry, OpenZeppelin, Chainlink VRF v2.5 + Automation, Aave v3, Next.js 14 (App Router), wagmi v2, viem, RainbowKit v2, Tailwind CSS

---

## File Map

```
no_lose_lottery/
  contract/
    foundry.toml
    remappings.txt
    src/
      NoLoseLottery.sol          ← main contract
      interfaces/
        IPool.sol                ← minimal Aave v3 interface
    test/
      NoLoseLottery.t.sol        ← all tests
      mocks/
        MockUSDC.sol             ← mintable ERC20 (6 decimals)
        MockAToken.sol           ← mintable/burnable ERC20 (6 decimals)
        MockAavePool.sol         ← supply/withdraw/addYield
        MockVRFCoordinator.sol   ← requestRandomWords stub
    script/
      Deploy.s.sol               ← mainnet deployment script
  frontend/
    .env.local                   ← contract addresses, WC project ID
    package.json
    next.config.ts
    tailwind.config.ts
    src/
      app/
        layout.tsx               ← providers wrapper
        page.tsx                 ← home: pool stats
        account/
          page.tsx               ← deposit & withdraw
        history/
          page.tsx               ← draw history
      components/
        PoolStats.tsx            ← live prize pool, total deposited, countdown
        DepositWithdraw.tsx      ← deposit/withdraw form with approval flow
        DrawHistory.tsx          ← paginated DrawCompleted events
      lib/
        contract.ts              ← ABI, addresses, typed wagmi hooks
        format.ts                ← USDC formatting helpers
      providers.tsx              ← RainbowKit + wagmi + react-query setup
```

---

## Ticket Accumulator — Key Concept

Before reading the tasks, understand this invariant:

- `accumulatedTicketsPerUSDC` is a global counter that increases by `elapsed * PRECISION` every second **when `totalDeposited > 0`** (where `PRECISION = 1e18`).
- User tickets = `pendingTickets[user] + (accumulatedTicketsPerUSDC - ticketSnapshot[user]) * deposits[user] / PRECISION`
- On any deposit or withdrawal: lock in pending tickets, then update the snapshot.
- On withdrawal (any amount): forfeit all tickets (set `pendingTickets[user] = 0`, update snapshot).
- After each draw: reset `accumulatedTicketsPerUSDC = 0`, `lastAccumulatorUpdate = block.timestamp`, and zero out all depositors' `pendingTickets` and `ticketSnapshot`.

---

## Task 1: Scaffold Foundry Project

**Files:**
- Create: `contract/foundry.toml`
- Create: `contract/remappings.txt`
- Create: `contract/src/.gitkeep`

- [ ] **Step 1: Initialize Foundry project**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
mkdir contract && cd contract
forge init --no-git --no-commit .
rm -rf src/Counter.sol test/Counter.t.sol script/Counter.s.sol
```

- [ ] **Step 2: Install dependencies**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge install OpenZeppelin/openzeppelin-contracts --no-commit
forge install smartcontractkit/chainlink --no-commit
```

- [ ] **Step 3: Write foundry.toml**

Replace the generated `foundry.toml` with:

```toml
[profile.default]
src = "src"
out = "out"
libs = ["lib"]
test = "test"
script = "script"
solc_version = "0.8.20"
optimizer = true
optimizer_runs = 200
via_ir = false
fuzz = { runs = 256 }

[profile.ci]
fuzz = { runs = 1000 }
```

- [ ] **Step 4: Write remappings.txt**

```
@openzeppelin/contracts/=lib/openzeppelin-contracts/contracts/
@chainlink/contracts/=lib/chainlink/contracts/
```

- [ ] **Step 5: Confirm it compiles**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge build
```

Expected: `Nothing to compile` or success with no errors.

- [ ] **Step 6: Commit**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
git add contract/
git commit -m "chore: scaffold foundry project with dependencies"
```

---

## Task 2: Write Mock Contracts

**Files:**
- Create: `contract/test/mocks/MockUSDC.sol`
- Create: `contract/test/mocks/MockAToken.sol`
- Create: `contract/test/mocks/MockAavePool.sol`
- Create: `contract/test/mocks/MockVRFCoordinator.sol`

- [ ] **Step 1: Write MockUSDC.sol**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MockUSDC is ERC20 {
    constructor() ERC20("Mock USDC", "USDC") {}

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}
```

- [ ] **Step 2: Write MockAToken.sol**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @dev Represents Aave's aUSDC. MockAavePool is the only caller of mint/burn.
contract MockAToken is ERC20 {
    constructor() ERC20("Mock aUSDC", "aUSDC") {}

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function burn(address from, uint256 amount) external {
        _burn(from, amount);
    }
}
```

- [ ] **Step 3: Write MockAavePool.sol**

```solidity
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
```

- [ ] **Step 4: Write MockVRFCoordinator.sol**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {VRFV2PlusClient} from "@chainlink/contracts/src/v0.8/vrf/dev/libraries/VRFV2PlusClient.sol";
import {VRFConsumerBaseV2Plus} from "@chainlink/contracts/src/v0.8/vrf/dev/VRFConsumerBaseV2Plus.sol";

/// @dev Minimal coordinator stub — only implements requestRandomWords.
///      Tests use vm.prank(address(this)) + rawFulfillRandomWords to inject randomness.
contract MockVRFCoordinator {
    uint256 private _nextRequestId = 1;

    function requestRandomWords(VRFV2PlusClient.RandomWordsRequest calldata)
        external
        returns (uint256 requestId)
    {
        return _nextRequestId++;
    }

    /// @dev Call this from tests to simulate the VRF callback.
    function fulfillRandomWords(address consumer, uint256 requestId, uint256[] memory words) external {
        VRFConsumerBaseV2Plus(consumer).rawFulfillRandomWords(requestId, words);
    }
}
```

- [ ] **Step 5: Confirm mocks compile**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge build
```

Expected: no errors.

- [ ] **Step 6: Commit**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
git add contract/test/mocks/
git commit -m "test: add mock contracts for Aave, VRF, and USDC"
```

---

## Task 3: IPool Interface + Contract Skeleton

**Files:**
- Create: `contract/src/interfaces/IPool.sol`
- Create: `contract/src/NoLoseLottery.sol`
- Create: `contract/test/NoLoseLottery.t.sol`

- [ ] **Step 1: Write IPool.sol**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IPool {
    function supply(address asset, uint256 amount, address onBehalfOf, uint16 referralCode) external;
    function withdraw(address asset, uint256 amount, address to) external returns (uint256);
}
```

- [ ] **Step 2: Write NoLoseLottery.sol skeleton**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {VRFConsumerBaseV2Plus} from "@chainlink/contracts/src/v0.8/vrf/dev/VRFConsumerBaseV2Plus.sol";
import {VRFV2PlusClient} from "@chainlink/contracts/src/v0.8/vrf/dev/libraries/VRFV2PlusClient.sol";
import {AutomationCompatibleInterface} from "@chainlink/contracts/src/v0.8/automation/AutomationCompatible.sol";
import {IPool} from "./interfaces/IPool.sol";

contract NoLoseLottery is Ownable, ReentrancyGuard, VRFConsumerBaseV2Plus, AutomationCompatibleInterface {
    using SafeERC20 for IERC20;

    uint256 private constant PRECISION = 1e18;
    uint256 public constant DRAW_INTERVAL = 7 days;
    uint16 private constant REQUEST_CONFIRMATIONS = 3;
    uint32 private constant CALLBACK_GAS_LIMIT = 2_000_000;
    uint32 private constant NUM_WORDS = 1;

    IERC20 public immutable usdc;
    IERC20 public immutable aUsdc;
    IPool public immutable aavePool;
    bytes32 public immutable keyHash;
    uint256 public immutable subscriptionId;

    // Deposits
    mapping(address => uint256) public deposits;
    uint256 public totalDeposited;
    address[] public depositors;
    mapping(address => uint256) private _depositorIndex; // 1-indexed; 0 = not present

    // Time-weighted ticket accumulator
    uint256 public accumulatedTicketsPerUSDC;
    uint256 public lastAccumulatorUpdate;
    mapping(address => uint256) public ticketSnapshot;
    mapping(address => uint256) public pendingTickets;

    // Draw state
    uint256 public lastDrawTimestamp;
    uint256 public pendingRequestId;

    event Deposited(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event DrawRequested(uint256 indexed requestId);
    event DrawCompleted(uint256 indexed requestId, address indexed winner, uint256 prize);
    event DrawSkipped(uint256 indexed requestId);

    constructor(
        address vrfCoordinator,
        bytes32 _keyHash,
        uint256 _subscriptionId,
        address _usdc,
        address _aUsdc,
        address _aavePool,
        address initialOwner
    ) Ownable(initialOwner) VRFConsumerBaseV2Plus(vrfCoordinator) {
        keyHash = _keyHash;
        subscriptionId = _subscriptionId;
        usdc = IERC20(_usdc);
        aUsdc = IERC20(_aUsdc);
        aavePool = IPool(_aavePool);
        lastDrawTimestamp = block.timestamp;
        lastAccumulatorUpdate = block.timestamp;
    }

    // ─── Internal helpers (stubs — implemented in later tasks) ──────────────

    function _updateAccumulator() internal {}
    function _lockPendingTickets(address user) internal {}
    function _removeDepositor(address user) internal {}

    // ─── View functions (stubs) ─────────────────────────────────────────────

    function getPrizePool() external view returns (uint256) { return 0; }
    function getUserTickets(address) external view returns (uint256) { return 0; }
    function getTotalTickets() external view returns (uint256) { return 0; }

    // ─── AutomationCompatibleInterface stubs ────────────────────────────────

    function checkUpkeep(bytes calldata) external pure override returns (bool, bytes memory) {
        return (false, "");
    }

    function performUpkeep(bytes calldata) external override {}

    // ─── VRF callback stub ──────────────────────────────────────────────────

    function fulfillRandomWords(uint256, uint256[] calldata) internal override {}
}
```

- [ ] **Step 3: Write the test file base**

```solidity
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
    address owner = makeAddr("owner");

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
            address(aavePool),
            owner
        );
    }

    function test_Constructor_SetsImmutables() public view {
        assertEq(address(lottery.usdc()), address(usdc));
        assertEq(address(lottery.aUsdc()), address(aUsdc));
        assertEq(address(lottery.aavePool()), address(aavePool));
        assertEq(lottery.keyHash(), KEY_HASH);
        assertEq(lottery.subscriptionId(), SUB_ID);
        assertEq(lottery.owner(), owner);
        assertEq(lottery.totalDeposited(), 0);
    }

    function test_Constructor_SetsDrawTimestamp() public view {
        assertEq(lottery.lastDrawTimestamp(), block.timestamp);
    }
}
```

- [ ] **Step 4: Run the constructor tests**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge test --match-test test_Constructor -vv
```

Expected: both tests PASS.

- [ ] **Step 5: Commit**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
git add contract/src/ contract/test/NoLoseLottery.t.sol
git commit -m "feat: add contract skeleton, IPool interface, and constructor tests"
```

---

## Task 4: Deposit Function

**Files:**
- Modify: `contract/src/NoLoseLottery.sol`
- Modify: `contract/test/NoLoseLottery.t.sol`

- [ ] **Step 1: Write failing deposit tests**

Add to `NoLoseLotteryTest` in `test/NoLoseLottery.t.sol`:

```solidity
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
```

- [ ] **Step 2: Run to confirm they fail**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge test --match-test test_Deposit -vv
```

Expected: multiple FAIL (deposit function is a stub).

- [ ] **Step 3: Implement `_updateAccumulator`, `_lockPendingTickets`, and `deposit`**

Replace the stub implementations in `NoLoseLottery.sol`:

```solidity
function _updateAccumulator() internal {
    uint256 elapsed = block.timestamp - lastAccumulatorUpdate;
    if (elapsed > 0 && totalDeposited > 0) {
        accumulatedTicketsPerUSDC += elapsed * PRECISION;
    }
    lastAccumulatorUpdate = block.timestamp;
}

function _lockPendingTickets(address user) internal {
    uint256 earned = (accumulatedTicketsPerUSDC - ticketSnapshot[user]) * deposits[user] / PRECISION;
    pendingTickets[user] += earned;
    ticketSnapshot[user] = accumulatedTicketsPerUSDC;
}

function deposit(uint256 amount) external nonReentrant {
    require(amount > 0, "Amount must be > 0");

    _updateAccumulator();
    _lockPendingTickets(msg.sender);

    usdc.safeTransferFrom(msg.sender, address(this), amount);

    if (deposits[msg.sender] == 0) {
        _depositorIndex[msg.sender] = depositors.length + 1;
        depositors.push(msg.sender);
    }

    deposits[msg.sender] += amount;
    totalDeposited += amount;

    usdc.approve(address(aavePool), amount);
    aavePool.supply(address(usdc), amount, address(this), 0);

    emit Deposited(msg.sender, amount);
}
```

- [ ] **Step 4: Run deposit tests**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge test --match-test test_Deposit -vv
```

Expected: all PASS.

- [ ] **Step 5: Commit**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
git add contract/
git commit -m "feat: implement deposit with Aave supply and accumulator"
```

---

## Task 5: Withdraw Function

**Files:**
- Modify: `contract/src/NoLoseLottery.sol`
- Modify: `contract/test/NoLoseLottery.t.sol`

- [ ] **Step 1: Write failing withdraw tests**

Add to `NoLoseLotteryTest`:

```solidity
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
```

- [ ] **Step 2: Run to confirm they fail**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge test --match-test test_Withdraw -vv
```

Expected: multiple FAIL.

- [ ] **Step 3: Implement `_removeDepositor` and `withdraw`**

Replace stubs in `NoLoseLottery.sol`:

```solidity
function _removeDepositor(address user) internal {
    uint256 idx = _depositorIndex[user] - 1;
    uint256 lastIdx = depositors.length - 1;
    if (idx != lastIdx) {
        address last = depositors[lastIdx];
        depositors[idx] = last;
        _depositorIndex[last] = idx + 1;
    }
    depositors.pop();
    _depositorIndex[user] = 0;
}

function withdraw(uint256 amount) external nonReentrant {
    require(amount > 0, "Amount must be > 0");
    require(deposits[msg.sender] >= amount, "Insufficient balance");

    _updateAccumulator();

    // Any withdrawal forfeits all accumulated tickets
    pendingTickets[msg.sender] = 0;
    ticketSnapshot[msg.sender] = accumulatedTicketsPerUSDC;

    deposits[msg.sender] -= amount;
    totalDeposited -= amount;

    if (deposits[msg.sender] == 0) {
        _removeDepositor(msg.sender);
    }

    aavePool.withdraw(address(usdc), amount, msg.sender);

    emit Withdrawn(msg.sender, amount);
}
```

- [ ] **Step 4: Run withdraw tests**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge test --match-test test_Withdraw -vv
```

Expected: all PASS.

- [ ] **Step 5: Run all tests**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge test -vv
```

Expected: all PASS.

- [ ] **Step 6: Commit**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
git add contract/
git commit -m "feat: implement withdraw with ticket forfeiture and depositor cleanup"
```

---

## Task 6: Ticket View Functions

**Files:**
- Modify: `contract/src/NoLoseLottery.sol`
- Modify: `contract/test/NoLoseLottery.t.sol`

- [ ] **Step 1: Write failing view tests**

Add to `NoLoseLotteryTest`:

```solidity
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
```

- [ ] **Step 2: Run to confirm they fail**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge test --match-test "test_Get" -vv
```

Expected: FAIL (stubs return 0).

- [ ] **Step 3: Implement view functions**

Replace the stub view functions in `NoLoseLottery.sol`:

```solidity
function getPrizePool() external view returns (uint256) {
    uint256 aUsdcBalance = aUsdc.balanceOf(address(this));
    return aUsdcBalance > totalDeposited ? aUsdcBalance - totalDeposited : 0;
}

function getUserTickets(address user) external view returns (uint256) {
    uint256 currentAccumulator = _currentAccumulator();
    return pendingTickets[user]
        + (currentAccumulator - ticketSnapshot[user]) * deposits[user] / PRECISION;
}

function getTotalTickets() external view returns (uint256) {
    uint256 currentAccumulator = _currentAccumulator();
    uint256 total = 0;
    uint256 n = depositors.length;
    for (uint256 i = 0; i < n; i++) {
        address d = depositors[i];
        total += pendingTickets[d] + (currentAccumulator - ticketSnapshot[d]) * deposits[d] / PRECISION;
    }
    return total;
}

/// @dev Read-only version of _updateAccumulator — does not write state.
function _currentAccumulator() internal view returns (uint256) {
    if (totalDeposited == 0) return accumulatedTicketsPerUSDC;
    uint256 elapsed = block.timestamp - lastAccumulatorUpdate;
    return accumulatedTicketsPerUSDC + elapsed * PRECISION;
}
```

- [ ] **Step 4: Run view tests**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge test --match-test "test_Get" -vv
```

Expected: all PASS.

- [ ] **Step 5: Run all tests**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge test -vv
```

Expected: all PASS.

- [ ] **Step 6: Commit**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
git add contract/
git commit -m "feat: implement ticket view functions and prize pool calculation"
```

---

## Task 7: Chainlink Automation (checkUpkeep + performUpkeep)

**Files:**
- Modify: `contract/src/NoLoseLottery.sol`
- Modify: `contract/test/NoLoseLottery.t.sol`

- [ ] **Step 1: Write failing automation tests**

Add to `NoLoseLotteryTest`:

```solidity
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
```

- [ ] **Step 2: Run to confirm they fail**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge test --match-test "test_CheckUpkeep\|test_PerformUpkeep" -vv
```

Expected: multiple FAIL.

- [ ] **Step 3: Implement checkUpkeep and performUpkeep**

Replace the stubs in `NoLoseLottery.sol`:

```solidity
function checkUpkeep(bytes calldata)
    external
    view
    override
    returns (bool upkeepNeeded, bytes memory)
{
    upkeepNeeded = block.timestamp >= lastDrawTimestamp + DRAW_INTERVAL
        && pendingRequestId == 0;
}

function performUpkeep(bytes calldata) external override {
    require(block.timestamp >= lastDrawTimestamp + DRAW_INTERVAL, "Too early");
    require(pendingRequestId == 0, "Draw already pending");

    uint256 requestId = s_vrfCoordinator.requestRandomWords(
        VRFV2PlusClient.RandomWordsRequest({
            keyHash: keyHash,
            subId: subscriptionId,
            requestConfirmations: REQUEST_CONFIRMATIONS,
            callbackGasLimit: CALLBACK_GAS_LIMIT,
            numWords: NUM_WORDS,
            extraArgs: VRFV2PlusClient._argsToBytes(
                VRFV2PlusClient.ExtraArgsV1({nativePayment: false})
            )
        })
    );

    pendingRequestId = requestId;
    emit DrawRequested(requestId);
}
```

- [ ] **Step 4: Run automation tests**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge test --match-test "test_CheckUpkeep\|test_PerformUpkeep" -vv
```

Expected: all PASS.

- [ ] **Step 5: Commit**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
git add contract/
git commit -m "feat: implement checkUpkeep and performUpkeep for Chainlink Automation"
```

---

## Task 8: fulfillRandomWords — Winner Selection

**Files:**
- Modify: `contract/src/NoLoseLottery.sol`
- Modify: `contract/test/NoLoseLottery.t.sol`

- [ ] **Step 1: Write failing draw tests**

Add to `NoLoseLotteryTest`:

```solidity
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

    // totalTickets = (alice: 1e6 * 86400) + (bob: 9e6 * 86400) = 10e6 * 86400
    // Contract picks: winnerTicket = randomWord % totalTickets
    // Alice's range: [0, 1e6 * 86400)
    // Bob's range:   [1e6 * 86400, 10e6 * 86400)
    // Choose 5e6 * 86400 — it's already < totalTickets so % is a no-op, lands in Bob's range.
    _fulfillDraw(requestId, 5e6 * 86400);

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
```

- [ ] **Step 2: Run to confirm they fail**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge test --match-test "test_FulfillRandomWords" -vv
```

Expected: multiple FAIL.

- [ ] **Step 3: Implement fulfillRandomWords**

Replace the stub in `NoLoseLottery.sol`:

```solidity
function fulfillRandomWords(uint256 requestId, uint256[] calldata randomWords) internal override {
    require(requestId == pendingRequestId, "Unknown request");

    pendingRequestId = 0;
    lastDrawTimestamp = block.timestamp;

    _updateAccumulator();

    uint256 n = depositors.length;
    uint256[] memory ticketCounts = new uint256[](n);
    uint256 totalTickets = 0;

    for (uint256 i = 0; i < n; i++) {
        address d = depositors[i];
        uint256 tickets = pendingTickets[d]
            + (accumulatedTicketsPerUSDC - ticketSnapshot[d]) * deposits[d] / PRECISION;
        ticketCounts[i] = tickets;
        totalTickets += tickets;
    }

    // Reset all ticket state for the next period
    accumulatedTicketsPerUSDC = 0;
    lastAccumulatorUpdate = block.timestamp;
    for (uint256 i = 0; i < n; i++) {
        pendingTickets[depositors[i]] = 0;
        ticketSnapshot[depositors[i]] = 0;
    }

    if (totalTickets == 0) {
        emit DrawSkipped(requestId);
        return;
    }

    // Cumulative sum walk to find winner
    uint256 winnerTicket = randomWords[0] % totalTickets;
    address winner;
    uint256 cumulative = 0;
    for (uint256 i = 0; i < n; i++) {
        cumulative += ticketCounts[i];
        if (winnerTicket < cumulative) {
            winner = depositors[i];
            break;
        }
    }

    uint256 prize = aUsdc.balanceOf(address(this)) - totalDeposited;
    if (prize > 0 && winner != address(0)) {
        aavePool.withdraw(address(usdc), prize, winner);
        emit DrawCompleted(requestId, winner, prize);
    }
}
```

- [ ] **Step 4: Run fulfillRandomWords tests**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge test --match-test "test_FulfillRandomWords" -vv
```

Expected: all PASS.

- [ ] **Step 5: Run all tests**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge test -vv
```

Expected: all PASS.

- [ ] **Step 6: Commit**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
git add contract/
git commit -m "feat: implement fulfillRandomWords with proportional winner selection"
```

---

## Task 9: Edge Case Tests

**Files:**
- Modify: `contract/test/NoLoseLottery.t.sol`

- [ ] **Step 1: Write edge case tests**

Add to `NoLoseLotteryTest`:

```solidity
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
```

- [ ] **Step 2: Run edge case tests**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge test --match-test "test_Draw_\|test_Multi\|test_Fuzz" -vv
```

Expected: all PASS.

- [ ] **Step 3: Run full test suite**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge test -vv
```

Expected: all PASS. Note the final count — this is the baseline.

- [ ] **Step 4: Commit**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
git add contract/test/
git commit -m "test: add edge case and fuzz tests for draw, depositor integrity"
```

---

## Task 10: Deploy Script

**Files:**
- Create: `contract/script/Deploy.s.sol`
- Create: `contract/.env.example`

- [ ] **Step 1: Write Deploy.s.sol**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {NoLoseLottery} from "../src/NoLoseLottery.sol";

contract Deploy is Script {
    // Ethereum mainnet Chainlink VRF v2.5
    address constant VRF_COORDINATOR = 0xD7f86b4b8Cae7D942340FF628F82735b7a20893A;
    bytes32 constant KEY_HASH = 0x8077df514608a09f83e4e8d300645594e5d7234665448ba83f51a50f842bd3d9;

    // Ethereum mainnet Aave v3
    address constant AAVE_POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address constant A_USDC = 0x98C23E9d8f34FEFb1B7BD6a91B7AF122a7CD2EB7;

    function run() external {
        uint256 subscriptionId = vm.envUint("CHAINLINK_SUB_ID");
        address deployer = vm.envAddress("DEPLOYER_ADDRESS");

        vm.startBroadcast();

        NoLoseLottery lottery = new NoLoseLottery(
            VRF_COORDINATOR,
            KEY_HASH,
            subscriptionId,
            USDC,
            A_USDC,
            AAVE_POOL,
            deployer
        );

        console.log("NoLoseLottery deployed at:", address(lottery));

        vm.stopBroadcast();
    }
}
```

- [ ] **Step 2: Write .env.example**

```bash
# contract/.env.example
PRIVATE_KEY=0x...
DEPLOYER_ADDRESS=0x...
CHAINLINK_SUB_ID=123
ETHERSCAN_API_KEY=...
RPC_URL=https://mainnet.infura.io/v3/...
```

- [ ] **Step 3: Verify script compiles**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/contract
forge build
```

Expected: no errors.

- [ ] **Step 4: Commit**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
git add contract/script/ contract/.env.example
git commit -m "feat: add deployment script for Ethereum mainnet"
```

---

## Task 11: Scaffold Next.js Frontend

**Files:**
- Create: `frontend/` (entire Next.js project)

- [ ] **Step 1: Create Next.js app**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
npx create-next-app@latest frontend \
  --typescript \
  --tailwind \
  --eslint \
  --app \
  --src-dir \
  --no-import-alias
```

When prompted, accept all defaults.

- [ ] **Step 2: Install web3 dependencies**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/frontend
npm install wagmi viem @tanstack/react-query @rainbow-me/rainbowkit
```

- [ ] **Step 3: Write .env.local**

```bash
# frontend/.env.local
NEXT_PUBLIC_WALLET_CONNECT_ID=your_walletconnect_project_id
NEXT_PUBLIC_LOTTERY_ADDRESS=0x0000000000000000000000000000000000000000
NEXT_PUBLIC_USDC_ADDRESS=0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48
```

- [ ] **Step 4: Confirm dev server starts**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/frontend
npm run dev
```

Expected: server starts on http://localhost:3000 with default Next.js page.

Stop the server with Ctrl+C.

- [ ] **Step 5: Commit**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
git add frontend/
git commit -m "feat: scaffold Next.js frontend with wagmi and RainbowKit"
```

---

## Task 12: Providers + Contract Config

**Files:**
- Create: `frontend/src/providers.tsx`
- Create: `frontend/src/lib/contract.ts`
- Create: `frontend/src/lib/format.ts`
- Modify: `frontend/src/app/layout.tsx`

- [ ] **Step 1: Write providers.tsx**

```tsx
// frontend/src/providers.tsx
'use client';

import { RainbowKitProvider, getDefaultConfig } from '@rainbow-me/rainbowkit';
import { WagmiProvider } from 'wagmi';
import { mainnet } from 'wagmi/chains';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import '@rainbow-me/rainbowkit/styles.css';

const config = getDefaultConfig({
  appName: 'No-Loss Lottery',
  projectId: process.env.NEXT_PUBLIC_WALLET_CONNECT_ID!,
  chains: [mainnet],
  ssr: true,
});

const queryClient = new QueryClient();

export function Providers({ children }: { children: React.ReactNode }) {
  return (
    <WagmiProvider config={config}>
      <QueryClientProvider client={queryClient}>
        <RainbowKitProvider>{children}</RainbowKitProvider>
      </QueryClientProvider>
    </WagmiProvider>
  );
}
```

- [ ] **Step 2: Write lib/contract.ts**

```typescript
// frontend/src/lib/contract.ts
import { parseAbi } from 'viem';

export const LOTTERY_ADDRESS = process.env.NEXT_PUBLIC_LOTTERY_ADDRESS as `0x${string}`;
export const USDC_ADDRESS = process.env.NEXT_PUBLIC_USDC_ADDRESS as `0x${string}`;

export const LOTTERY_ABI = parseAbi([
  'function deposit(uint256 amount) external',
  'function withdraw(uint256 amount) external',
  'function deposits(address) external view returns (uint256)',
  'function totalDeposited() external view returns (uint256)',
  'function getPrizePool() external view returns (uint256)',
  'function getUserTickets(address user) external view returns (uint256)',
  'function getTotalTickets() external view returns (uint256)',
  'function lastDrawTimestamp() external view returns (uint256)',
  'function DRAW_INTERVAL() external view returns (uint256)',
  'event Deposited(address indexed user, uint256 amount)',
  'event Withdrawn(address indexed user, uint256 amount)',
  'event DrawCompleted(uint256 indexed requestId, address indexed winner, uint256 prize)',
  'event DrawSkipped(uint256 indexed requestId)',
]);

export const USDC_ABI = parseAbi([
  'function approve(address spender, uint256 amount) external returns (bool)',
  'function allowance(address owner, address spender) external view returns (uint256)',
  'function balanceOf(address) external view returns (uint256)',
]);
```

- [ ] **Step 3: Write lib/format.ts**

```typescript
// frontend/src/lib/format.ts

/** Format a USDC amount (6 decimals) as a dollar string, e.g. "$1,234.56" */
export function formatUSDC(amount: bigint): string {
  const dollars = Number(amount) / 1_000_000;
  return new Intl.NumberFormat('en-US', {
    style: 'currency',
    currency: 'USD',
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  }).format(dollars);
}

/** Format seconds remaining as "Xd Xh Xm" */
export function formatCountdown(seconds: number): string {
  if (seconds <= 0) return 'Drawing soon...';
  const d = Math.floor(seconds / 86400);
  const h = Math.floor((seconds % 86400) / 3600);
  const m = Math.floor((seconds % 3600) / 60);
  return [d > 0 && `${d}d`, h > 0 && `${h}h`, `${m}m`].filter(Boolean).join(' ');
}

/** Shorten an address for display: 0x1234...5678 */
export function shortAddress(address: string): string {
  return `${address.slice(0, 6)}...${address.slice(-4)}`;
}
```

- [ ] **Step 4: Update app/layout.tsx**

Replace the contents of `frontend/src/app/layout.tsx`:

```tsx
import type { Metadata } from 'next';
import { Geist } from 'next/font/google';
import { Providers } from '@/providers';
import './globals.css';

const geist = Geist({ subsets: ['latin'] });

export const metadata: Metadata = {
  title: 'No-Loss Lottery',
  description: 'Prize-linked savings — deposit USDC, win weekly prizes, never lose principal.',
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body className={geist.className}>
        <Providers>{children}</Providers>
      </body>
    </html>
  );
}
```

- [ ] **Step 5: Confirm dev server starts without errors**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/frontend
npm run dev
```

Expected: server starts, no TypeScript or import errors in terminal.

Stop with Ctrl+C.

- [ ] **Step 6: Commit**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
git add frontend/src/
git commit -m "feat: add wagmi providers, contract ABI config, and formatting utilities"
```

---

## Task 13: Home Page — Pool Stats

**Files:**
- Create: `frontend/src/components/PoolStats.tsx`
- Modify: `frontend/src/app/page.tsx`

- [ ] **Step 1: Write PoolStats.tsx**

```tsx
// frontend/src/components/PoolStats.tsx
'use client';

import { useReadContract } from 'wagmi';
import { ConnectButton } from '@rainbow-me/rainbowkit';
import Link from 'next/link';
import { LOTTERY_ADDRESS, LOTTERY_ABI } from '@/lib/contract';
import { formatUSDC, formatCountdown } from '@/lib/format';
import { useEffect, useState } from 'react';

export function PoolStats() {
  const { data: prizePool } = useReadContract({
    address: LOTTERY_ADDRESS,
    abi: LOTTERY_ABI,
    functionName: 'getPrizePool',
  });

  const { data: totalDeposited } = useReadContract({
    address: LOTTERY_ADDRESS,
    abi: LOTTERY_ABI,
    functionName: 'totalDeposited',
  });

  const { data: lastDraw } = useReadContract({
    address: LOTTERY_ADDRESS,
    abi: LOTTERY_ABI,
    functionName: 'lastDrawTimestamp',
  });

  const [countdown, setCountdown] = useState('');

  useEffect(() => {
    if (!lastDraw) return;
    const update = () => {
      const nextDraw = Number(lastDraw) + 7 * 24 * 3600;
      const remaining = nextDraw - Math.floor(Date.now() / 1000);
      setCountdown(formatCountdown(remaining));
    };
    update();
    const id = setInterval(update, 60_000);
    return () => clearInterval(id);
  }, [lastDraw]);

  return (
    <div className="min-h-screen bg-gray-950 text-white flex flex-col">
      <header className="flex justify-between items-center px-6 py-4 border-b border-gray-800">
        <h1 className="text-xl font-bold">No-Loss Lottery</h1>
        <nav className="flex gap-6 items-center">
          <Link href="/account" className="text-gray-400 hover:text-white">Account</Link>
          <Link href="/history" className="text-gray-400 hover:text-white">History</Link>
          <ConnectButton />
        </nav>
      </header>

      <main className="flex-1 flex flex-col items-center justify-center gap-8 px-4">
        <p className="text-gray-400 text-lg text-center max-w-md">
          Deposit USDC. Earn tickets. Win weekly prizes. Your principal is always safe.
        </p>

        <div className="grid grid-cols-1 sm:grid-cols-3 gap-6 w-full max-w-2xl">
          <StatCard
            label="Current Prize Pool"
            value={prizePool !== undefined ? formatUSDC(prizePool) : '...'}
          />
          <StatCard
            label="Total Deposited"
            value={totalDeposited !== undefined ? formatUSDC(totalDeposited) : '...'}
          />
          <StatCard
            label="Next Draw In"
            value={countdown || '...'}
          />
        </div>

        <Link
          href="/account"
          className="mt-4 px-8 py-3 bg-indigo-600 hover:bg-indigo-500 rounded-lg font-semibold"
        >
          Deposit USDC
        </Link>
      </main>
    </div>
  );
}

function StatCard({ label, value }: { label: string; value: string }) {
  return (
    <div className="bg-gray-900 rounded-xl p-6 text-center border border-gray-800">
      <p className="text-gray-400 text-sm mb-1">{label}</p>
      <p className="text-2xl font-bold">{value}</p>
    </div>
  );
}
```

- [ ] **Step 2: Update app/page.tsx**

```tsx
// frontend/src/app/page.tsx
import { PoolStats } from '@/components/PoolStats';

export default function Home() {
  return <PoolStats />;
}
```

- [ ] **Step 3: Verify in browser**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/frontend
npm run dev
```

Open http://localhost:3000. Expected: dark page with three stat cards showing "..." (no contract deployed yet), nav links, and a "Deposit USDC" button.

Stop with Ctrl+C.

- [ ] **Step 4: Commit**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
git add frontend/src/
git commit -m "feat: add home page with live pool stats and countdown"
```

---

## Task 14: Account Page — Deposit & Withdraw

**Files:**
- Create: `frontend/src/components/DepositWithdraw.tsx`
- Create: `frontend/src/app/account/page.tsx`

- [ ] **Step 1: Write DepositWithdraw.tsx**

```tsx
// frontend/src/components/DepositWithdraw.tsx
'use client';

import { useState } from 'react';
import { useAccount, useReadContract, useWriteContract, useWaitForTransactionReceipt, usePublicClient } from 'wagmi';
import { parseUnits } from 'viem';
import { LOTTERY_ADDRESS, USDC_ADDRESS, LOTTERY_ABI, USDC_ABI } from '@/lib/contract';
import { formatUSDC } from '@/lib/format';

export function DepositWithdraw() {
  const { address, isConnected } = useAccount();
  const [depositInput, setDepositInput] = useState('');
  const [withdrawInput, setWithdrawInput] = useState('');
  const { writeContractAsync } = useWriteContract();
  const publicClient = usePublicClient();
  const [txHash, setTxHash] = useState<`0x${string}` | undefined>();

  const { data: userBalance } = useReadContract({
    address: LOTTERY_ADDRESS,
    abi: LOTTERY_ABI,
    functionName: 'deposits',
    args: [address!],
    query: { enabled: !!address },
  });

  const { data: userTickets } = useReadContract({
    address: LOTTERY_ADDRESS,
    abi: LOTTERY_ABI,
    functionName: 'getUserTickets',
    args: [address!],
    query: { enabled: !!address },
  });

  const { data: totalTickets } = useReadContract({
    address: LOTTERY_ADDRESS,
    abi: LOTTERY_ABI,
    functionName: 'getTotalTickets',
  });

  const { data: allowance } = useReadContract({
    address: USDC_ADDRESS,
    abi: USDC_ABI,
    functionName: 'allowance',
    args: [address!, LOTTERY_ADDRESS],
    query: { enabled: !!address },
  });

  const { isLoading: isTxPending } = useWaitForTransactionReceipt({ hash: txHash });

  const winProbability =
    userTickets && totalTickets && totalTickets > 0n
      ? ((Number(userTickets) / Number(totalTickets)) * 100).toFixed(2)
      : '0.00';

  async function handleDeposit() {
    if (!depositInput || !address) return;
    const amount = parseUnits(depositInput, 6);

    if ((allowance ?? 0n) < amount) {
      const approveTx = await writeContractAsync({
        address: USDC_ADDRESS,
        abi: USDC_ABI,
        functionName: 'approve',
        args: [LOTTERY_ADDRESS, amount],
      });
      setTxHash(approveTx);
      await publicClient!.waitForTransactionReceipt({ hash: approveTx });
    }

    const depositTx = await writeContractAsync({
      address: LOTTERY_ADDRESS,
      abi: LOTTERY_ABI,
      functionName: 'deposit',
      args: [amount],
    });
    setTxHash(depositTx);
    setDepositInput('');
  }

  async function handleWithdraw() {
    if (!withdrawInput || !address) return;
    const amount = parseUnits(withdrawInput, 6);
    const tx = await writeContractAsync({
      address: LOTTERY_ADDRESS,
      abi: LOTTERY_ABI,
      functionName: 'withdraw',
      args: [amount],
    });
    setTxHash(tx);
    setWithdrawInput('');
  }

  if (!isConnected) {
    return (
      <div className="text-center py-20 text-gray-400">
        Connect your wallet to deposit or withdraw.
      </div>
    );
  }

  return (
    <div className="max-w-lg mx-auto py-12 px-4 space-y-8">
      {/* Stats */}
      <div className="bg-gray-900 rounded-xl p-6 border border-gray-800 space-y-3">
        <Row label="Your Deposit" value={userBalance !== undefined ? formatUSDC(userBalance) : '...'} />
        <Row label="Your Tickets" value={userTickets !== undefined ? Number(userTickets).toLocaleString() : '...'} />
        <Row label="Win Probability" value={`${winProbability}%`} />
      </div>

      {/* Deposit */}
      <section className="bg-gray-900 rounded-xl p-6 border border-gray-800 space-y-4">
        <h2 className="font-semibold text-lg">Deposit USDC</h2>
        <input
          type="number"
          placeholder="Amount (USDC)"
          value={depositInput}
          onChange={(e) => setDepositInput(e.target.value)}
          className="w-full bg-gray-800 rounded-lg px-4 py-3 text-white placeholder-gray-500 focus:outline-none"
        />
        <button
          onClick={handleDeposit}
          disabled={isTxPending || !depositInput}
          className="w-full py-3 bg-indigo-600 hover:bg-indigo-500 disabled:opacity-50 rounded-lg font-semibold"
        >
          {isTxPending ? 'Pending...' : 'Deposit'}
        </button>
      </section>

      {/* Withdraw */}
      <section className="bg-gray-900 rounded-xl p-6 border border-gray-800 space-y-4">
        <h2 className="font-semibold text-lg">Withdraw USDC</h2>
        <p className="text-sm text-yellow-400">
          Warning: withdrawing before the weekly draw forfeits all your accumulated tickets.
        </p>
        <input
          type="number"
          placeholder="Amount (USDC)"
          value={withdrawInput}
          onChange={(e) => setWithdrawInput(e.target.value)}
          className="w-full bg-gray-800 rounded-lg px-4 py-3 text-white placeholder-gray-500 focus:outline-none"
        />
        <button
          onClick={handleWithdraw}
          disabled={isTxPending || !withdrawInput}
          className="w-full py-3 bg-red-700 hover:bg-red-600 disabled:opacity-50 rounded-lg font-semibold"
        >
          {isTxPending ? 'Pending...' : 'Withdraw'}
        </button>
      </section>
    </div>
  );
}

function Row({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex justify-between text-sm">
      <span className="text-gray-400">{label}</span>
      <span className="font-medium">{value}</span>
    </div>
  );
}
```

- [ ] **Step 2: Write app/account/page.tsx**

```tsx
// frontend/src/app/account/page.tsx
import { DepositWithdraw } from '@/components/DepositWithdraw';
import Link from 'next/link';
import { ConnectButton } from '@rainbow-me/rainbowkit';

export default function AccountPage() {
  return (
    <div className="min-h-screen bg-gray-950 text-white">
      <header className="flex justify-between items-center px-6 py-4 border-b border-gray-800">
        <Link href="/" className="text-xl font-bold">No-Loss Lottery</Link>
        <nav className="flex gap-6 items-center">
          <Link href="/history" className="text-gray-400 hover:text-white">History</Link>
          <ConnectButton />
        </nav>
      </header>
      <DepositWithdraw />
    </div>
  );
}
```

- [ ] **Step 3: Verify in browser**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/frontend
npm run dev
```

Open http://localhost:3000/account. Expected: page shows "Connect your wallet" message if not connected. After connecting, shows deposit/withdraw forms with stats.

Stop with Ctrl+C.

- [ ] **Step 4: Commit**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
git add frontend/src/
git commit -m "feat: add account page with deposit, withdraw, and win probability display"
```

---

## Task 15: History Page — Draw Events

**Files:**
- Create: `frontend/src/components/DrawHistory.tsx`
- Create: `frontend/src/app/history/page.tsx`

- [ ] **Step 1: Write DrawHistory.tsx**

```tsx
// frontend/src/components/DrawHistory.tsx
'use client';

import { usePublicClient } from 'wagmi';
import { useEffect, useState } from 'react';
import { parseAbiItem } from 'viem';
import { LOTTERY_ADDRESS } from '@/lib/contract';
import { formatUSDC, shortAddress } from '@/lib/format';

interface DrawEvent {
  requestId: bigint;
  winner: string;
  prize: bigint;
  blockNumber: bigint;
  date?: string;
}

export function DrawHistory() {
  const client = usePublicClient();
  const [draws, setDraws] = useState<DrawEvent[]>([]);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    if (!client) return;

    async function fetchDraws() {
      const logs = await client!.getLogs({
        address: LOTTERY_ADDRESS,
        event: parseAbiItem(
          'event DrawCompleted(uint256 indexed requestId, address indexed winner, uint256 prize)'
        ),
        fromBlock: 'earliest',
        toBlock: 'latest',
      });

      const events = await Promise.all(
        logs.map(async (log) => {
          const block = await client!.getBlock({ blockNumber: log.blockNumber });
          return {
            requestId: log.args.requestId!,
            winner: log.args.winner!,
            prize: log.args.prize!,
            blockNumber: log.blockNumber,
            date: new Date(Number(block.timestamp) * 1000).toLocaleDateString('en-US', {
              year: 'numeric', month: 'short', day: 'numeric',
            }),
          };
        })
      );

      setDraws(events.reverse()); // newest first
      setLoading(false);
    }

    fetchDraws();
  }, [client]);

  if (loading) {
    return <p className="text-center py-20 text-gray-400">Loading draw history...</p>;
  }

  if (draws.length === 0) {
    return <p className="text-center py-20 text-gray-400">No draws have occurred yet.</p>;
  }

  return (
    <div className="max-w-2xl mx-auto py-12 px-4">
      <h2 className="text-2xl font-bold mb-6">Draw History</h2>
      <div className="space-y-3">
        {draws.map((draw) => (
          <div
            key={draw.requestId.toString()}
            className="bg-gray-900 rounded-xl p-5 border border-gray-800 flex justify-between items-center"
          >
            <div>
              <p className="text-sm text-gray-400">{draw.date}</p>
              <p className="font-mono text-sm mt-1">{shortAddress(draw.winner)}</p>
            </div>
            <p className="text-lg font-bold text-green-400">{formatUSDC(draw.prize)}</p>
          </div>
        ))}
      </div>
    </div>
  );
}
```

- [ ] **Step 2: Write app/history/page.tsx**

```tsx
// frontend/src/app/history/page.tsx
import { DrawHistory } from '@/components/DrawHistory';
import Link from 'next/link';
import { ConnectButton } from '@rainbow-me/rainbowkit';

export default function HistoryPage() {
  return (
    <div className="min-h-screen bg-gray-950 text-white">
      <header className="flex justify-between items-center px-6 py-4 border-b border-gray-800">
        <Link href="/" className="text-xl font-bold">No-Loss Lottery</Link>
        <nav className="flex gap-6 items-center">
          <Link href="/account" className="text-gray-400 hover:text-white">Account</Link>
          <ConnectButton />
        </nav>
      </header>
      <DrawHistory />
    </div>
  );
}
```

- [ ] **Step 3: Verify in browser**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/frontend
npm run dev
```

Open http://localhost:3000/history. Expected: "No draws have occurred yet." (since contract is not deployed).

Stop with Ctrl+C.

- [ ] **Step 4: Run TypeScript check**

```bash
cd /Users/joshrossi/Code/no_lose_lottery/frontend
npx tsc --noEmit
```

Expected: no errors.

- [ ] **Step 5: Final commit**

```bash
cd /Users/joshrossi/Code/no_lose_lottery
git add frontend/src/
git commit -m "feat: add draw history page sourced from on-chain DrawCompleted events"
```

---

## Post-Deployment Checklist

After deploying the contract to mainnet with `Deploy.s.sol`:

1. Register the contract on [https://automation.chain.link](https://automation.chain.link) — fund with LINK
2. Add the contract address as a consumer on [https://vrf.chain.link](https://vrf.chain.link) — fund subscription with LINK
3. Update `frontend/.env.local` with the real `NEXT_PUBLIC_LOTTERY_ADDRESS`
4. Verify contract on Etherscan: `forge verify-contract <address> src/NoLoseLottery.sol:NoLoseLottery --etherscan-api-key $ETHERSCAN_API_KEY --chain mainnet`
