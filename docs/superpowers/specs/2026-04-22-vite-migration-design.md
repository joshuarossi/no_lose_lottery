# Next.js → Vite SPA Migration

**Date:** 2026-04-22  
**Scope:** `frontend/` directory only  
**Goal:** Replace Next.js with a plain React + Vite SPA deployable to Cloudflare Pages CDN

---

## Context

The frontend is a pure client-side dapp — all components use `'use client'`, there are no server components, server actions, or API routes. Next.js adds build complexity and SSR machinery that is never used. Migrating to Vite produces a static bundle that can be hosted on any CDN with no server required.

---

## Architecture

Entry point chain: `index.html` → `src/main.tsx` → `src/App.tsx` (routes + providers) → page components.

```
frontend/
  index.html              # HTML shell — title, meta, module script entry
  vite.config.ts          # Vite config with React plugin and @ alias
  public/
    _redirects            # Cloudflare Pages SPA fallback: /* /index.html 200
  src/
    main.tsx              # ReactDOM.createRoot bootstrap, imports index.css + fontsource
    App.tsx               # BrowserRouter with 3 routes, wraps Providers
    index.css             # renamed from src/app/globals.css
    providers.tsx         # wagmi + RainbowKit + TanStack Query (ssr: true removed)
    pages/
      Home.tsx            # was src/app/page.tsx
      Account.tsx         # was src/app/account/page.tsx
      History.tsx         # was src/app/history/page.tsx
    components/           # unchanged
    lib/                  # unchanged except env var prefix
```

`src/app/` is deleted entirely.

---

## Package Changes

**Remove:**
- `next`
- `eslint-config-next`

**Add:**
- `vite`
- `@vitejs/plugin-react`
- `react-router-dom`
- `@fontsource/geist`

**Scripts:**

| Before | After |
|--------|-------|
| `next dev` | `vite` |
| `next build` | `vite build` |
| `next start` | `vite preview` |
| `eslint` | `eslint` (unchanged) |

---

## File-by-File Changes

### New files

**`index.html`**  
Standard HTML shell. Contains `<title>No-Loss Lottery</title>`, description meta tag, and `<script type="module" src="/src/main.tsx">`.

**`vite.config.ts`**  
Configures `@vitejs/plugin-react` and a path alias: `@` → `./src`.

**`src/main.tsx`**  
Imports `@fontsource/geist`, imports `./index.css`, mounts `<App />` to `#root`.

**`src/App.tsx`**  
Wraps `<Providers>` around a `<BrowserRouter>` with three `<Route>` definitions:
- `/` → `<Home />`
- `/account` → `<Account />`
- `/history` → `<History />`

**`public/_redirects`**  
Single line telling Cloudflare Pages to serve `index.html` for all paths (client-side routing fallback):
```
/* /index.html 200
```

### Modified files

**`src/providers.tsx`**  
Remove `ssr: true` from `getDefaultConfig` — not needed in a client-only SPA.

**`src/lib/contract.ts`**  
Replace all `process.env.NEXT_PUBLIC_X` with `import.meta.env.VITE_X`.

**`.env.local`**  
Rename all three variables:
- `NEXT_PUBLIC_WALLET_CONNECT_ID` → `VITE_WALLET_CONNECT_ID`
- `NEXT_PUBLIC_LOTTERY_ADDRESS` → `VITE_LOTTERY_ADDRESS`
- `NEXT_PUBLIC_USDC_ADDRESS` → `VITE_USDC_ADDRESS`

**`src/pages/Home.tsx`** (was `src/app/page.tsx`)  
No logic changes. Remove `'use client'` directive (not needed outside Next.js).

**`src/pages/Account.tsx`** (was `src/app/account/page.tsx`)  
Replace `import Link from 'next/link'` → `import { Link } from 'react-router-dom'`. Remove `'use client'`.

**`src/pages/History.tsx`** (was `src/app/history/page.tsx`)  
Same as Account — swap Link import, remove `'use client'`.

**`src/components/PoolStats.tsx`**  
Replace `import Link from 'next/link'` → `import { Link } from 'react-router-dom'`. Remove `'use client'` directive.

**`src/components/DepositWithdraw.tsx`**, **`src/components/DrawHistory.tsx`**  
Remove `'use client'` directive only — no other changes needed.

**`tsconfig.json`**  
Update for Vite: set `"target": "ES2020"`, `"useDefineForClassFields": true`, `"module": "ESNext"`, `"moduleResolution": "bundler"`, include `"types": ["vite/client"]`. Remove any Next.js plugin reference.

**`eslint.config.mjs`**  
Remove `eslint-config-next` from extends/plugins.

**`postcss.config.mjs`**  
No changes needed — `@tailwindcss/postcss` works with Vite.

### Deleted files

- `next.config.ts`
- `next-env.d.ts`
- `tsconfig.tsbuildinfo`
- `src/app/` (entire directory)
- `public/next.svg`, `public/vercel.svg`, `public/file.svg`, `public/globe.svg`, `public/window.svg`

---

## Environment Variables

The Vite convention exposes only variables prefixed with `VITE_` to client code via `import.meta.env`. All three existing vars are renamed accordingly. No new variables are added.

---

## Font

`next/font/google` (which fetched Geist at build time) is replaced with `@fontsource/geist`, an npm package that bundles the font files. Imported once in `src/main.tsx` — no Google Fonts network request at runtime, same zero-layout-shift behavior.

---

## Cloudflare Pages Deployment

| Setting | Value |
|---------|-------|
| Build command | `npm run build` |
| Build output directory | `dist` |
| Root directory | `frontend` |

The `public/_redirects` file handles SPA routing: any path not matching a static asset falls back to `index.html`, letting React Router handle navigation client-side.

---

## What Does Not Change

- All component logic (`DepositWithdraw`, `DrawHistory`, `PoolStats`) — untouched
- `src/lib/format.ts` — untouched
- wagmi/RainbowKit/TanStack Query stack — same versions
- Tailwind CSS v4 setup — unchanged
- Contract ABI and address config structure — same, just env var prefix

---

## Out of Scope

- Upgrading wagmi, RainbowKit, or viem versions
- Changing the UI or any visual design
- Adding new pages or features
- CI/CD pipeline setup for Cloudflare Pages (beyond documenting build settings)
