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
