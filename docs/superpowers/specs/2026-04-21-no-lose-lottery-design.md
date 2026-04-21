# No-Loss Lottery — Design Spec

**Date:** 2026-04-21

## Overview

A prize-linked savings account on Ethereum mainnet. Users deposit USDC and never risk their principal. The contract lends all deposits on Aave v3 to generate yield. That yield is pooled and awarded weekly to a single winner selected via Chainlink VRF. Draws are triggered automatically by Chainlink Automation — no human intervention required.

---

## Core Guarantees

- **No loss of principal**: only Aave yield is distributed as prizes, never any depositor's USDC
- **Worst case for any user**: deposit USDC → withdraw USDC in full → win nothing (but lose nothing)
- **Forfeiture rule**: withdrawing before a draw forfeits all accumulated tickets for that period; the user still receives their full principal

---

## Smart Contract

### Stack

- Solidity ^0.8.20
- Foundry (testing, deployment scripts)
- OpenZeppelin: `Ownable`, `ReentrancyGuard`, `IERC20`
- Aave v3: `IPool`, `IAToken`
- Chainlink VRF v2.5: `VRFConsumerBaseV2Plus`
- Chainlink Automation: `AutomationCompatibleInterface`

### Architecture

Single contract `NoLoseLottery` inheriting `Ownable`, `ReentrancyGuard`, `VRFConsumerBaseV2Plus`, and `AutomationCompatibleInterface`.

The contract holds aUSDC (Aave's interest-bearing token) internally. Users only ever interact with plain USDC — the Aave integration is entirely invisible to them.

### State

```solidity
// Deposits
mapping(address => uint256) public deposits;       // user USDC balance (6 decimals)
uint256 public totalDeposited;                      // total USDC deposited across all users
address[] public depositors;                        // iterable list for draw

// Time-weighted ticket accounting
uint256 public accumulatedTicketsPerUSDC;           // global accumulator (increases each second)
uint256 public lastAccumulatorUpdate;               // timestamp of last global update
mapping(address => uint256) public ticketSnapshot;  // accumulator value at user's last interaction
mapping(address => uint256) public pendingTickets;  // tickets locked in from prior interactions

// Draw state
uint256 public lastDrawTimestamp;                   // timestamp of last completed draw
uint256 public constant DRAW_INTERVAL = 7 days;
uint256 public pendingRequestId;                    // Chainlink VRF request in flight

// Chainlink config
bytes32 public keyHash;
uint256 public subscriptionId;
```

### Ticket Accounting — Continuous Accumulator

Tickets represent `USDC × hours on deposit` for the current draw period. The mechanism:

- A global `accumulatedTicketsPerUSDC` increases continuously at `1/3600` per second (1 ticket per USDC per hour)
- On every deposit or withdrawal, the contract:
  1. Updates the global accumulator: `accumulatedTicketsPerUSDC += (now - lastAccumulatorUpdate) * totalDeposited / 3600`
  2. Locks in the user's earned tickets: `pendingTickets[user] += (accumulatedTicketsPerUSDC - ticketSnapshot[user]) * deposits[user]`
  3. Snapshots the current accumulator for that user

This is O(1) gas per deposit/withdrawal. Ticket counts only matter within a single draw period — they reset to zero after each draw.

### Core Functions

**`deposit(uint256 amount)`**
- Pulls USDC from user via `transferFrom`
- Updates accumulator and locks in existing pending tickets
- Records new balance; adds to `depositors` array if first deposit
- Deposits USDC into Aave, receiving aUSDC

**`withdraw(uint256 amount)`**
- Updates accumulator; forfeits accumulated tickets (zeroes `pendingTickets` and updates snapshot)
- Redeems aUSDC from Aave, sends USDC to user
- Updates `deposits` and `totalDeposited`; removes from `depositors` array if balance reaches zero

**`checkUpkeep(bytes calldata) → (bool upkeepNeeded, bytes memory)`**
- Returns `true` if `block.timestamp >= lastDrawTimestamp + DRAW_INTERVAL` and no VRF request is in flight

**`performUpkeep(bytes calldata)`**
- Called by Chainlink Automation when `checkUpkeep` returns true
- Requests randomness from Chainlink VRF; stores `pendingRequestId`

**`fulfillRandomWords(uint256 requestId, uint256[] memory randomWords)`**
- Called by Chainlink VRF with the random value
- Iterates `depositors`, computes each user's final ticket count
- Cumulative sum walk to find the winner (users with zero tickets at draw time are skipped)
- Calculates prize: `aUSDC.balanceOf(address(this)) - totalDeposited`
- Redeems prize from Aave, transfers USDC to winner
- Resets all ticket state (`pendingTickets`, `ticketSnapshot`, `accumulatedTicketsPerUSDC`, `lastAccumulatorUpdate`)
- Sets `lastDrawTimestamp = block.timestamp`

### Eligibility Rule

A depositor is only eligible to win if they have USDC deposited at the exact moment `fulfillRandomWords` executes. Any withdrawal (partial or full) before the draw forfeits **all** accumulated tickets for that period — ticket accrual restarts from zero on the remaining balance after a withdrawal. This keeps the rule simple and discourages gaming.

**Edge case — no eligible depositors:** If `fulfillRandomWords` runs and all ticket counts are zero (e.g., all users withdrew), the draw is skipped, the prize accumulates into the next period, and `lastDrawTimestamp` is still updated so the 7-day interval resets.

### Prize Pool

`prize = aUSDC.balanceOf(address(this)) - totalDeposited`

This is always non-negative (Aave only accrues interest, never reduces principal under normal conditions). Principal is never distributed as prize.

### Chainlink Setup

Two Chainlink services are required at deployment:
- **VRF v2.5 subscription**: funded with LINK, contract address added as consumer
- **Automation upkeep**: registered with the contract address, funded with LINK

Both are managed via the Chainlink dashboard at https://automation.chain.link and https://vrf.chain.link.

---

## Frontend

### Stack

- Next.js 14 (App Router)
- wagmi + viem
- RainbowKit (wallet connection)
- Tailwind CSS

### Pages

**`/` — Pool Stats (Home)**
- Live prize pool: current aUSDC yield accrued (`aUSDC.balanceOf(contract) - totalDeposited`)
- Total USDC deposited in pool
- Countdown to next draw
- Recent winners table (date, address, prize amount — sourced from contract events)

**`/account` — Deposit & Withdraw**
- Requires connected wallet
- Shows: user's current deposit, their current ticket count, their win probability (`userTickets / totalTickets`)
- Deposit flow: input amount → approve USDC → deposit
- Withdraw flow: input amount → withdraw (with warning that tickets will be forfeited)
- Ticket count and win probability update in real time (computed off-chain from contract state + elapsed time)

**`/history` — Draw History**
- Paginated list of all past draws
- Columns: draw date, winner address, prize amount (USDC)
- Sourced from `DrawCompleted` events

### Key Events (emitted by contract)

```solidity
event Deposited(address indexed user, uint256 amount);
event Withdrawn(address indexed user, uint256 amount);
event DrawRequested(uint256 indexed requestId);
event DrawCompleted(uint256 indexed requestId, address indexed winner, uint256 prize);
```

---

## Data Flow

```
User deposits USDC
  → contract calls Aave Pool.supply()
  → contract holds aUSDC (accrues interest silently)

[7 days pass]

Chainlink Automation calls performUpkeep()
  → contract requests VRF randomness

Chainlink VRF calls fulfillRandomWords()
  → contract iterates depositors, computes time-weighted tickets
  → selects winner via cumulative sum
  → redeems yield from Aave (aUSDC → USDC)
  → transfers prize USDC to winner
  → resets ticket state, updates lastDrawTimestamp

User withdraws
  → contract calls Aave Pool.withdraw()
  → user receives full USDC principal
```

---

## Security Considerations

- `ReentrancyGuard` on all state-modifying external functions
- Only Chainlink VRF coordinator can call `fulfillRandomWords` (enforced by `VRFConsumerBaseV2Plus`)
- Only Chainlink Automation can call `performUpkeep` (can be restricted via `msg.sender` check or left open — open is standard)
- Aave's `supply`/`withdraw` are trusted external calls; slippage is not a concern for USDC (1:1 with aUSDC)
- O(n) iteration at draw time: acceptable for v1; gas limit becomes a concern above ~500 depositors

---

## Out of Scope (v1)

- Multiple winners or tiered prizes
- Multiple supported tokens
- Upgradeable proxy pattern
- Emergency pause / migration mechanism (owner can add post-launch if needed)
- Gas optimization for large depositor counts
