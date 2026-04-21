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
