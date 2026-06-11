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
