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
