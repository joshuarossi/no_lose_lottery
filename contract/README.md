# No-Loss Lottery — Smart Contract

Foundry project for the `NoLoseLottery` Solidity contract.

## Contract overview

Single contract managing USDC deposits, Aave v3 yield generation, and weekly Chainlink VRF draws. See the [root README](../README.md) for full architecture and the [design spec](../docs/superpowers/specs/2026-04-21-no-lose-lottery-design.md) for invariants.

**Key files:**
- [src/NoLoseLottery.sol](src/NoLoseLottery.sol) — main contract
- [src/interfaces/IPool.sol](src/interfaces/IPool.sol) — minimal Aave v3 interface
- [test/NoLoseLottery.t.sol](test/NoLoseLottery.t.sol) — 35 tests (unit, edge cases, fuzz)
- [test/mocks/](test/mocks/) — MockUSDC, MockAToken, MockAavePool, MockVRFCoordinator
- [script/Deploy.s.sol](script/Deploy.s.sol) — mainnet deployment script

## Public interface

| Function | Purpose |
|----------|---------|
| `deposit(uint256 amount)` | Deposit USDC — supplies to Aave, updates ticket accumulator |
| `withdraw(uint256 amount)` | Withdraw USDC — forfeits all tickets for current period |
| `getPrizePool()` | Current yield (aUSDC balance − totalDeposited) |
| `getUserTickets(address)` | User's tickets, including real-time accrual |
| `getTotalTickets()` | Sum of all depositor tickets |
| `checkUpkeep(bytes)` | Chainlink Automation — returns true when draw is due |
| `performUpkeep(bytes)` | Chainlink Automation — requests VRF randomness |

## Events

- `Deposited(address indexed user, uint256 amount)`
- `Withdrawn(address indexed user, uint256 amount)`
- `DrawRequested(uint256 indexed requestId)`
- `DrawCompleted(uint256 indexed requestId, address indexed winner, uint256 prize)`
- `DrawSkipped(uint256 indexed requestId)` — emitted when a draw has no depositors

## Development

### Prerequisites

Install [Foundry](https://book.getfoundry.sh/getting-started/installation):
```bash
curl -L https://foundry.paradigm.xyz | bash
foundryup
```

### Common commands

```bash
forge install                                       # install deps (done once)
forge build                                         # compile
forge test                                          # run all 35 tests
forge test --match-test Withdraw -vv                # filter + verbosity
forge test --match-contract NoLoseLotteryTest -vvv  # trace failing tests
forge test --gas-report                             # gas breakdown
FOUNDRY_PROFILE=ci forge test                       # fuzz with 1000 runs
forge fmt                                           # format
forge snapshot                                      # gas snapshot
```

### Solc version

Pinned to `0.8.26` in [foundry.toml](foundry.toml). The `^0.8.20` pragma allows any newer 0.8.x; 0.8.22+ is required for the `Contract.Event` emit syntax used in tests.

## Deployment

### Mainnet

Prerequisites:
- Active Chainlink VRF v2.5 subscription funded with LINK → [vrf.chain.link](https://vrf.chain.link)
- Chainlink Automation registration (done post-deploy) → [automation.chain.link](https://automation.chain.link)

Fill in `.env`:
```bash
PRIVATE_KEY=0x...
CHAINLINK_SUB_ID=<your subscription id>
RPC_URL=https://mainnet.infura.io/v3/...
ETHERSCAN_API_KEY=...
```

Deploy:
```bash
source .env
forge script script/Deploy.s.sol \
  --rpc-url $RPC_URL \
  --private-key $PRIVATE_KEY \
  --broadcast \
  --verify \
  --etherscan-api-key $ETHERSCAN_API_KEY
```

### Post-deployment

1. Register the deployed contract as a VRF consumer on your subscription
2. Register the contract on [automation.chain.link](https://automation.chain.link), fund with LINK
3. Update `frontend/.env.local` with `NEXT_PUBLIC_LOTTERY_ADDRESS`

## Mainnet addresses (used by Deploy.s.sol)

| Contract | Address |
|----------|---------|
| Aave v3 Pool | `0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2` |
| USDC | `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` |
| aUSDC | `0x98c23e9D8F34fEfb1B7bd6a91B7Af122a7cd2eB7` |
| VRF v2.5 Coordinator | `0xD7f86b4b8Cae7D942340FF628F82735b7a20893a` |
| VRF v2.5 200 gwei keyHash | `0x8077df514608a09f83e4e8d300645594e5d7234665448ba83f51a50f842bd3d9` |
