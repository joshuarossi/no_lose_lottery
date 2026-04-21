# No-Loss Lottery

A prize-linked savings dApp on Ethereum mainnet. Deposit USDC, earn time-weighted lottery tickets, and a single weekly winner receives all Aave-generated yield. **Your principal is always fully returnable.**

> Inspired by PoolTogether's prize-savings model, built from scratch with Chainlink VRF v2.5, Chainlink Automation, and Aave v3.

## How it works

1. **Deposit USDC** into the lottery contract — it's automatically supplied to Aave v3 to earn yield.
2. **Accrue tickets** proportional to `amount × time_on_deposit` (1 ticket per USDC per hour).
3. **Weekly draw** triggered trustlessly by Chainlink Automation: VRF picks a winner weighted by ticket share.
4. **Winner receives all yield** accrued during the period. Principal is never touched.
5. **Withdraw any time** — but any withdrawal (partial or full) forfeits your tickets for the current period.

Worst case: you deposit, withdraw your full principal, and win nothing. You cannot lose funds.

## Repository layout

```
no_lose_lottery/
├── contract/              Foundry project — Solidity contract + tests + deploy script
│   ├── src/
│   │   ├── NoLoseLottery.sol
│   │   └── interfaces/IPool.sol
│   ├── test/
│   │   ├── NoLoseLottery.t.sol        35 tests (unit + edge-case + fuzz)
│   │   └── mocks/                      MockUSDC, MockAavePool, MockVRFCoordinator
│   └── script/Deploy.s.sol             Mainnet deployment
│
├── frontend/              Next.js 16 + wagmi v2 + RainbowKit v2
│   └── src/
│       ├── app/                        Home, /account, /history
│       ├── components/                 PoolStats, DepositWithdraw, DrawHistory
│       └── lib/                        ABI, formatters
│
└── docs/superpowers/
    ├── specs/                          Design spec
    └── plans/                          Step-by-step implementation plan
```

## Architecture

### Smart contract

Single `NoLoseLottery` contract inheriting:
- `ReentrancyGuard` — protects deposit/withdraw
- `VRFConsumerBaseV2Plus` — Chainlink VRF v2.5 (also provides `ConfirmedOwner` for access control)
- `AutomationCompatibleInterface` — Chainlink Automation

**Ticket accounting — O(1) continuous accumulator:**

A global `accumulatedTicketsPerUSDC` ticks upward each second. On any deposit or withdrawal:
1. Update the global accumulator
2. Lock in the user's earned tickets: `pendingTickets[user] += (accumulator - ticketSnapshot[user]) * deposits[user]`
3. Snapshot the user's accumulator value

This avoids any per-user iteration for the common case. Only the draw itself walks the depositors list.

**Draw flow (weekly):**
1. Chainlink Automation calls `performUpkeep()` once `DRAW_INTERVAL` elapses since last draw
2. Contract requests randomness from Chainlink VRF v2.5
3. VRF callback `fulfillRandomWords()`:
   - Computes total tickets across all depositors
   - Picks a winner via cumulative-sum walk (O(n) depositors, one-time per draw)
   - Withdraws yield (`aUSDC.balanceOf(this) - totalDeposited`) from Aave to the winner
   - Resets all ticket state

### External dependencies (mainnet)

| Service | Purpose | Address |
|---------|---------|---------|
| Aave v3 Pool | Yield generation | `0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2` |
| USDC | Deposit asset | `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` |
| aUSDC | Yield-bearing receipt | `0x98c23e9D8F34fEfb1B7bd6a91B7Af122a7cd2eB7` |
| Chainlink VRF v2.5 Coordinator | Randomness | `0xD7f86b4b8Cae7D942340FF628F82735b7a20893a` |

## Getting started

### Contract

```bash
cd contract
forge install                   # pull OpenZeppelin + Chainlink + forge-std
forge build
forge test                      # 35 tests, runs in ~200ms
forge test -vv                  # with trace output
forge test --match-test Fuzz    # run fuzz tests only
```

**Deploy to mainnet:**

```bash
cp .env.example .env            # fill in PRIVATE_KEY, CHAINLINK_SUB_ID, RPC_URL, ETHERSCAN_API_KEY
source .env
forge script script/Deploy.s.sol \
  --rpc-url $RPC_URL \
  --private-key $PRIVATE_KEY \
  --broadcast \
  --verify \
  --etherscan-api-key $ETHERSCAN_API_KEY
```

**Post-deployment checklist:**
1. Register the contract on [automation.chain.link](https://automation.chain.link) and fund with LINK
2. Add the contract as a consumer on your [VRF subscription](https://vrf.chain.link) and fund with LINK
3. Update `frontend/.env.local` with `NEXT_PUBLIC_LOTTERY_ADDRESS`

### Frontend

```bash
cd frontend
npm install
cp .env.local.example .env.local    # set NEXT_PUBLIC_WALLET_CONNECT_ID
npm run dev                         # http://localhost:3000
```

Required env vars:
- `NEXT_PUBLIC_WALLET_CONNECT_ID` — from [cloud.walletconnect.com](https://cloud.walletconnect.com)
- `NEXT_PUBLIC_LOTTERY_ADDRESS` — deployed contract address
- `NEXT_PUBLIC_USDC_ADDRESS` — mainnet USDC address

## Testing

The contract test suite (`contract/test/NoLoseLottery.t.sol`) covers:

- **Constructor** — immutables, owner, draw timestamp
- **Deposit** — balance updates, Aave supply, depositor array, events, zero-amount revert
- **Withdraw** — full/partial withdrawal, ticket forfeiture, depositor cleanup, insufficient-balance revert
- **View functions** — `getUserTickets` time-proportionality, `getTotalTickets` summation, `getPrizePool` yield calculation
- **Chainlink Automation** — `checkUpkeep` interval gating, `performUpkeep` VRF request, double-request prevention
- **VRF fulfillment** — prize transfer, state reset, proportional winner selection, `DrawCompleted` event
- **Edge cases** — no depositors, no yield, skipped-draw prize accumulation, depositor swap-and-pop integrity
- **Fuzz** — deposit/withdraw round-trip across `uint96` range

Run with: `forge test -vv`.

## Security considerations

- **Reentrancy** — `nonReentrant` on deposit/withdraw; state updated before external calls
- **Precision** — time-weighted accumulator uses `PRECISION = 1e18`; ticket math avoids overflow for realistic USDC amounts and time windows
- **VRF request replay** — `pendingRequestId` is verified in `fulfillRandomWords`; `performUpkeep` rejects requests while one is pending
- **Zero-depositor draw** — emits `DrawSkipped`, advances timestamp, yield accumulates to next draw
- **Aave solvency** — this contract does not guarantee Aave liquidity. In the unlikely event Aave cannot honor withdrawals, the contract's `withdraw` will revert.

This contract has not been audited. Use at your own risk.

## Design & planning docs

- [Design spec](docs/superpowers/specs/2026-04-21-no-lose-lottery-design.md) — architecture, invariants, threat model
- [Implementation plan](docs/superpowers/plans/2026-04-21-no-lose-lottery.md) — task-by-task build plan

## License

MIT
