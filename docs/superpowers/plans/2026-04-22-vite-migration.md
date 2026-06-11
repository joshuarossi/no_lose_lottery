# Next.js → Vite SPA Migration Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace Next.js with React + Vite in the `frontend/` directory, producing a static SPA deployable to Cloudflare Pages.

**Architecture:** In-place migration — remove Next.js packages and conventions, introduce Vite with a `vite.config.ts` entry point, `index.html` shell, and `src/main.tsx` bootstrap. Three Next.js page files move to `src/pages/`. React Router v6 replaces Next.js file-based routing.

**Tech Stack:** Vite 6, React 19, React Router v6, wagmi v3, RainbowKit v2, TanStack Query v5, Tailwind CSS v4, @fontsource/geist, TypeScript 5, Cloudflare Pages

---

## File Map

| Action | Path | Responsibility |
|--------|------|----------------|
| Create | `index.html` | HTML shell — title, meta, module script |
| Create | `vite.config.ts` | Vite config — React plugin, `@` path alias |
| Create | `src/main.tsx` | ReactDOM bootstrap, font + CSS imports |
| Create | `src/App.tsx` | BrowserRouter + 3 routes, wraps Providers |
| Create | `src/index.css` | Tailwind import + theme (replaces `src/app/globals.css`) |
| Create | `src/pages/Home.tsx` | Was `src/app/page.tsx` |
| Create | `src/pages/Account.tsx` | Was `src/app/account/page.tsx` |
| Create | `src/pages/History.tsx` | Was `src/app/history/page.tsx` |
| Create | `public/_redirects` | Cloudflare Pages SPA routing fallback |
| Modify | `src/providers.tsx` | Remove `ssr: true` |
| Modify | `src/lib/contract.ts` | `NEXT_PUBLIC_` → `VITE_` env vars |
| Modify | `.env.local` | Rename 3 env var keys |
| Modify | `src/components/PoolStats.tsx` | `next/link` → react-router `Link`, remove `'use client'` |
| Modify | `src/components/DepositWithdraw.tsx` | Remove `'use client'` |
| Modify | `src/components/DrawHistory.tsx` | Remove `'use client'` |
| Modify | `tsconfig.json` | Remove Next.js plugin/includes, add `vite/client` types |
| Modify | `eslint.config.mjs` | Replace `eslint-config-next` with Vite equivalents |
| Modify | `package.json` | Swap deps + scripts (done in Task 1) |
| Delete | `next.config.ts` | No longer needed |
| Delete | `next-env.d.ts` | Replaced by `vite/client` types |
| Delete | `tsconfig.tsbuildinfo` | Stale Next.js incremental build cache |
| Delete | `src/app/` | Entire directory |
| Delete | `public/next.svg`, `vercel.svg`, `file.svg`, `globe.svg`, `window.svg` | Next.js boilerplate |
| Move | `src/app/favicon.ico` → `public/favicon.ico` | Vite serves from `public/` |

---

### Task 1: Swap npm packages and scripts

**Files:**
- Modify: `frontend/package.json`

- [ ] **Step 1: Remove Next.js packages**

Run from `frontend/`:
```bash
npm uninstall next eslint-config-next
```

- [ ] **Step 2: Install Vite ecosystem**

```bash
npm install --save-dev vite @vitejs/plugin-react
```

- [ ] **Step 3: Install React Router and Geist font**

```bash
npm install react-router-dom @fontsource/geist
```

- [ ] **Step 4: Install Vite-compatible ESLint plugins**

```bash
npm install --save-dev typescript-eslint eslint-plugin-react-hooks eslint-plugin-react-refresh globals @eslint/js
```

- [ ] **Step 5: Update scripts in package.json**

Replace the `"scripts"` block with:
```json
"scripts": {
  "dev": "vite",
  "build": "vite build",
  "preview": "vite preview",
  "lint": "eslint ."
},
```

- [ ] **Step 6: Commit**

```bash
git add package.json package-lock.json
git commit -m "chore: swap Next.js for Vite, add React Router and fontsource"
```

---

### Task 2: Create vite.config.ts and index.html

**Files:**
- Create: `frontend/vite.config.ts`
- Create: `frontend/index.html`

- [ ] **Step 1: Create vite.config.ts**

```ts
import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import { resolve } from 'path';

export default defineConfig({
  plugins: [react()],
  resolve: {
    alias: {
      '@': resolve(__dirname, './src'),
    },
  },
});
```

- [ ] **Step 2: Create index.html**

```html
<!doctype html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>No-Loss Lottery</title>
    <meta name="description" content="Prize-linked savings — deposit USDC, win weekly prizes, never lose principal." />
    <link rel="icon" href="/favicon.ico" />
  </head>
  <body>
    <div id="root"></div>
    <script type="module" src="/src/main.tsx"></script>
  </body>
</html>
```

- [ ] **Step 3: Commit**

```bash
git add vite.config.ts index.html
git commit -m "chore: add vite.config.ts and index.html entry point"
```

---

### Task 3: Create src/main.tsx and src/index.css

**Files:**
- Create: `frontend/src/main.tsx`
- Create: `frontend/src/index.css`

- [ ] **Step 1: Create src/index.css**

The existing `globals.css` references `--font-geist-sans` CSS variables injected by `next/font` — those no longer exist. Replace it entirely:

```css
@import "tailwindcss";

@theme inline {
  --font-sans: 'Geist', sans-serif;
}

body {
  font-family: 'Geist', sans-serif;
}
```

- [ ] **Step 2: Create src/main.tsx**

```tsx
import '@fontsource/geist';
import '@fontsource/geist/700.css';
import './index.css';
import React from 'react';
import ReactDOM from 'react-dom/client';
import App from './App';

ReactDOM.createRoot(document.getElementById('root')!).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>
);
```

- [ ] **Step 3: Commit**

```bash
git add src/main.tsx src/index.css
git commit -m "chore: add Vite entry point and updated CSS with fontsource Geist"
```

---

### Task 4: Create src/App.tsx

**Files:**
- Create: `frontend/src/App.tsx`

- [ ] **Step 1: Create src/App.tsx**

```tsx
import { BrowserRouter, Routes, Route } from 'react-router-dom';
import { Providers } from './providers';
import Home from './pages/Home';
import Account from './pages/Account';
import History from './pages/History';

export default function App() {
  return (
    <Providers>
      <BrowserRouter>
        <Routes>
          <Route path="/" element={<Home />} />
          <Route path="/account" element={<Account />} />
          <Route path="/history" element={<History />} />
        </Routes>
      </BrowserRouter>
    </Providers>
  );
}
```

- [ ] **Step 2: Commit**

```bash
git add src/App.tsx
git commit -m "feat: add App.tsx with React Router v6 routes"
```

---

### Task 5: Create src/pages/

**Files:**
- Create: `frontend/src/pages/Home.tsx`
- Create: `frontend/src/pages/Account.tsx`
- Create: `frontend/src/pages/History.tsx`

- [ ] **Step 1: Create src/pages/Home.tsx**

```tsx
import { PoolStats } from '../components/PoolStats';

export default function Home() {
  return <PoolStats />;
}
```

- [ ] **Step 2: Create src/pages/Account.tsx**

Note: `next/link` `href` prop becomes `to`, and `Link` is named import from react-router-dom.

```tsx
import { Link } from 'react-router-dom';
import { ConnectButton } from '@rainbow-me/rainbowkit';
import { DepositWithdraw } from '../components/DepositWithdraw';

export default function Account() {
  return (
    <div className="min-h-screen bg-gray-950 text-white">
      <header className="flex justify-between items-center px-6 py-4 border-b border-gray-800">
        <Link to="/" className="text-xl font-bold">No-Loss Lottery</Link>
        <nav className="flex gap-6 items-center">
          <Link to="/history" className="text-gray-400 hover:text-white">History</Link>
          <ConnectButton />
        </nav>
      </header>
      <DepositWithdraw />
    </div>
  );
}
```

- [ ] **Step 3: Create src/pages/History.tsx**

```tsx
import { Link } from 'react-router-dom';
import { ConnectButton } from '@rainbow-me/rainbowkit';
import { DrawHistory } from '../components/DrawHistory';

export default function History() {
  return (
    <div className="min-h-screen bg-gray-950 text-white">
      <header className="flex justify-between items-center px-6 py-4 border-b border-gray-800">
        <Link to="/" className="text-xl font-bold">No-Loss Lottery</Link>
        <nav className="flex gap-6 items-center">
          <Link to="/account" className="text-gray-400 hover:text-white">Account</Link>
          <ConnectButton />
        </nav>
      </header>
      <DrawHistory />
    </div>
  );
}
```

- [ ] **Step 4: Commit**

```bash
git add src/pages/
git commit -m "feat: add pages/ with React Router-compatible page components"
```

---

### Task 6: Update src/components/PoolStats.tsx

**Files:**
- Modify: `frontend/src/components/PoolStats.tsx`

`PoolStats` is the only component that uses `next/link`. It also needs `'use client'` removed and `href` → `to` on all `<Link>` usages.

- [ ] **Step 1: Replace the top of the file**

Old:
```tsx
'use client';

import { useReadContract } from 'wagmi';
import { ConnectButton } from '@rainbow-me/rainbowkit';
import Link from 'next/link';
```

New:
```tsx
import { useReadContract } from 'wagmi';
import { ConnectButton } from '@rainbow-me/rainbowkit';
import { Link } from 'react-router-dom';
```

- [ ] **Step 2: Update all Link props — replace href with to**

There are three `<Link>` usages in PoolStats. Find each one and change `href=` to `to=`:

```tsx
// Line ~47 — nav link
<Link to="/account" className="text-gray-400 hover:text-white">Account</Link>

// Line ~48 — nav link
<Link to="/history" className="text-gray-400 hover:text-white">History</Link>

// Line ~73 — CTA button
<Link
  to="/account"
  className="mt-4 px-8 py-3 bg-indigo-600 hover:bg-indigo-500 rounded-lg font-semibold"
>
  Deposit USDC
</Link>
```

- [ ] **Step 3: Verify the full file compiles**

```bash
npx tsc --noEmit
```

Expected: No errors related to PoolStats. (Other errors from not-yet-migrated files are fine at this stage.)

- [ ] **Step 4: Commit**

```bash
git add src/components/PoolStats.tsx
git commit -m "feat: update PoolStats to use react-router Link"
```

---

### Task 7: Remove 'use client' from remaining components

**Files:**
- Modify: `frontend/src/components/DepositWithdraw.tsx`
- Modify: `frontend/src/components/DrawHistory.tsx`

`'use client'` is a Next.js directive. Outside Next.js it is treated as a no-op string expression — harmless but misleading. Remove it.

- [ ] **Step 1: Remove 'use client' from DepositWithdraw.tsx**

Delete the first line of `src/components/DepositWithdraw.tsx`:
```tsx
'use client';
```

The second line (`import { useState } from 'react';`) becomes the new first line.

- [ ] **Step 2: Remove 'use client' from DrawHistory.tsx**

Delete the first line of `src/components/DrawHistory.tsx`:
```tsx
'use client';
```

- [ ] **Step 3: Commit**

```bash
git add src/components/DepositWithdraw.tsx src/components/DrawHistory.tsx
git commit -m "chore: remove Next.js 'use client' directives from components"
```

---

### Task 8: Update src/providers.tsx

**Files:**
- Modify: `frontend/src/providers.tsx`

`ssr: true` in wagmi's config enabled server-side rendering hydration. In a client-only Vite SPA there is no SSR, so this must be removed (leaving it in causes a hydration warning and unnecessary complexity).

Also remove the `'use client'` directive.

- [ ] **Step 1: Update providers.tsx**

Replace the entire file with:

```tsx
import { RainbowKitProvider, getDefaultConfig } from '@rainbow-me/rainbowkit';
import { WagmiProvider } from 'wagmi';
import { mainnet } from 'wagmi/chains';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import '@rainbow-me/rainbowkit/styles.css';

const config = getDefaultConfig({
  appName: 'No-Loss Lottery',
  projectId: import.meta.env.VITE_WALLET_CONNECT_ID,
  chains: [mainnet],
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

- [ ] **Step 2: Commit**

```bash
git add src/providers.tsx
git commit -m "chore: remove SSR config and use Vite env vars in providers"
```

---

### Task 9: Update env vars in src/lib/contract.ts and .env.local

**Files:**
- Modify: `frontend/src/lib/contract.ts`
- Modify: `frontend/.env.local`

Vite only exposes variables prefixed `VITE_` to client code via `import.meta.env`. Variables prefixed `NEXT_PUBLIC_` will be `undefined` at runtime.

- [ ] **Step 1: Update src/lib/contract.ts**

Replace the top two lines:

Old:
```ts
export const LOTTERY_ADDRESS = process.env.NEXT_PUBLIC_LOTTERY_ADDRESS as `0x${string}`;
export const USDC_ADDRESS = process.env.NEXT_PUBLIC_USDC_ADDRESS as `0x${string}`;
```

New:
```ts
export const LOTTERY_ADDRESS = import.meta.env.VITE_LOTTERY_ADDRESS as `0x${string}`;
export const USDC_ADDRESS = import.meta.env.VITE_USDC_ADDRESS as `0x${string}`;
```

Everything else in contract.ts is unchanged.

- [ ] **Step 2: Update .env.local**

Replace the contents of `.env.local`:

```
VITE_WALLET_CONNECT_ID=your_walletconnect_project_id
VITE_LOTTERY_ADDRESS=0x0000000000000000000000000000000000000000
VITE_USDC_ADDRESS=0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48
```

- [ ] **Step 3: Commit**

```bash
git add src/lib/contract.ts .env.local
git commit -m "chore: rename env vars from NEXT_PUBLIC_ to VITE_ prefix"
```

---

### Task 10: Update tsconfig.json and eslint.config.mjs

**Files:**
- Modify: `frontend/tsconfig.json`
- Modify: `frontend/eslint.config.mjs`

- [ ] **Step 1: Replace tsconfig.json**

Remove the Next.js `plugins` entry, Next.js-specific `include` paths, and `incremental` flag. Add `vite/client` to types:

```json
{
  "compilerOptions": {
    "target": "ES2020",
    "useDefineForClassFields": true,
    "lib": ["ES2020", "DOM", "DOM.Iterable"],
    "allowJs": true,
    "skipLibCheck": true,
    "strict": true,
    "noEmit": true,
    "esModuleInterop": true,
    "module": "ESNext",
    "moduleResolution": "bundler",
    "resolveJsonModule": true,
    "isolatedModules": true,
    "jsx": "react-jsx",
    "types": ["vite/client"],
    "paths": {
      "@/*": ["./src/*"]
    }
  },
  "include": ["src", "vite.config.ts"],
  "exclude": ["node_modules", "dist"]
}
```

- [ ] **Step 2: Run TypeScript check — expect clean**

```bash
npx tsc --noEmit
```

Expected: zero errors. If there are errors, fix them before proceeding.

- [ ] **Step 3: Replace eslint.config.mjs**

```mjs
import { defineConfig, globalIgnores } from 'eslint/config';
import js from '@eslint/js';
import globals from 'globals';
import tseslint from 'typescript-eslint';
import reactHooks from 'eslint-plugin-react-hooks';
import reactRefresh from 'eslint-plugin-react-refresh';

export default defineConfig([
  globalIgnores(['dist/**']),
  js.configs.recommended,
  ...tseslint.configs.recommended,
  {
    files: ['**/*.{ts,tsx}'],
    languageOptions: {
      globals: globals.browser,
    },
    plugins: {
      'react-hooks': reactHooks,
      'react-refresh': reactRefresh,
    },
    rules: {
      ...reactHooks.configs.recommended.rules,
      'react-refresh/only-export-components': ['warn', { allowConstantExport: true }],
    },
  },
]);
```

- [ ] **Step 4: Run lint — expect clean**

```bash
npm run lint
```

Expected: no errors (warnings about `react-refresh` are acceptable for non-component files).

- [ ] **Step 5: Commit**

```bash
git add tsconfig.json eslint.config.mjs
git commit -m "chore: update tsconfig and eslint config for Vite"
```

---

### Task 11: Delete old files, move favicon, add _redirects

> All commands in this task run from `frontend/`.

**Files:**
- Delete: `frontend/next.config.ts`
- Delete: `frontend/next-env.d.ts`
- Delete: `frontend/tsconfig.tsbuildinfo`
- Delete: `frontend/src/app/` (entire directory)
- Delete: `frontend/public/next.svg`, `vercel.svg`, `file.svg`, `globe.svg`, `window.svg`
- Move: `frontend/src/app/favicon.ico` → `frontend/public/favicon.ico`
- Create: `frontend/public/_redirects`

- [ ] **Step 1: Move favicon to public/**

```bash
mv src/app/favicon.ico public/favicon.ico
```

- [ ] **Step 2: Create public/_redirects**

```
/* /index.html 200
```

This single line tells Cloudflare Pages to serve `index.html` for any path that doesn't match a static file — enabling React Router to handle all navigation client-side.

- [ ] **Step 3: Delete Next.js files**

```bash
rm next.config.ts next-env.d.ts tsconfig.tsbuildinfo
rm -rf src/app
rm public/next.svg public/vercel.svg public/file.svg public/globe.svg public/window.svg
```

- [ ] **Step 4: Verify dev server starts**

```bash
npm run dev
```

Expected: Vite starts on `http://localhost:5173` with no errors. Open the URL and confirm:
- `/` loads the pool stats page
- `/account` loads the deposit/withdraw page
- `/history` loads the draw history page
- Navigating between pages via nav links works without full-page reload

- [ ] **Step 5: Verify production build**

```bash
npm run build
```

Expected: `dist/` directory created, build completes with no errors.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "chore: delete Next.js files, move favicon, add Cloudflare _redirects"
```

---

### Task 12: Final verification

- [ ] **Step 1: Clean install**

```bash
rm -rf node_modules
npm install
```

- [ ] **Step 2: TypeScript check**

```bash
npx tsc --noEmit
```

Expected: zero errors.

- [ ] **Step 3: Lint**

```bash
npm run lint
```

Expected: zero errors.

- [ ] **Step 4: Production build**

```bash
npm run build
```

Expected: `dist/` created successfully.

- [ ] **Step 5: Preview production build**

```bash
npm run preview
```

Open `http://localhost:4173` and verify all three routes (`/`, `/account`, `/history`) render correctly with no console errors.

- [ ] **Step 6: Final commit (if any fixups needed)**

```bash
git add -A
git commit -m "chore: final cleanup after Vite migration"
```

---

## Cloudflare Pages Deployment Settings

When connecting the repo in the Cloudflare Pages dashboard:

| Setting | Value |
|---------|-------|
| Framework preset | None (or Vite) |
| Build command | `npm run build` |
| Build output directory | `dist` |
| Root directory | `frontend` |

Environment variables to set in Cloudflare Pages dashboard (replacing `.env.local` values for production):
- `VITE_WALLET_CONNECT_ID`
- `VITE_LOTTERY_ADDRESS`
- `VITE_USDC_ADDRESS`
