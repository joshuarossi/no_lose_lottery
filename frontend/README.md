# No-Loss Lottery — Frontend

Next.js 16 web app for interacting with the `NoLoseLottery` contract.

See the [root README](../README.md) for the full project overview.

## Stack

- **Next.js 16** (App Router) + **React 19**
- **TypeScript** (`strict: true`, target ES2020)
- **Tailwind CSS 4**
- **wagmi v2** + **viem** — Ethereum client
- **RainbowKit v2** — wallet connection UI
- **@tanstack/react-query** — async state for wagmi hooks

## Pages

| Route | File | Purpose |
|-------|------|---------|
| `/` | [src/app/page.tsx](src/app/page.tsx) | Home — live pool stats, countdown to next draw |
| `/account` | [src/app/account/page.tsx](src/app/account/page.tsx) | Deposit, withdraw, ticket count, win probability |
| `/history` | [src/app/history/page.tsx](src/app/history/page.tsx) | Past draw winners sourced from on-chain `DrawCompleted` events |

## Structure

```
src/
├── app/                App Router routes
├── components/
│   ├── PoolStats.tsx
│   ├── DepositWithdraw.tsx
│   └── DrawHistory.tsx
├── lib/
│   ├── contract.ts     Contract ABI + addresses from env
│   └── format.ts       USDC, countdown, address formatters
└── providers.tsx       wagmi + RainbowKit + react-query wrapper
```

## Getting started

```bash
npm install
cp .env.local .env.local     # edit values below
npm run dev                  # http://localhost:3000
```

### Required environment variables

Create `.env.local`:

```bash
NEXT_PUBLIC_WALLET_CONNECT_ID=     # from https://cloud.walletconnect.com
NEXT_PUBLIC_LOTTERY_ADDRESS=0x...  # deployed NoLoseLottery address
NEXT_PUBLIC_USDC_ADDRESS=0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48
```

## Development

```bash
npm run dev          # dev server with hot reload
npm run build        # production build
npm run start        # run production build
npm run lint         # ESLint
npx tsc --noEmit     # TypeScript check
```

## Deployment

The easiest path is [Vercel](https://vercel.com/new) — it auto-detects Next.js. Set the env vars above in the Vercel project settings before the first deploy.

## Notes

- **`Next.js 16`** has breaking changes from older versions. Check `node_modules/next/dist/docs/` before touching framework internals.
- **BigInt literals** (`0n`) are used throughout; requires `target: "ES2020"` in `tsconfig.json`.
- **Chain config** — `mainnet` only by default. Add testnets (Sepolia, etc.) to `providers.tsx` if needed.
