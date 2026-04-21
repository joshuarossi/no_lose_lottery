'use client';

import { useState } from 'react';
import { useAccount, useReadContract, useWriteContract, useWaitForTransactionReceipt, usePublicClient } from 'wagmi';
import { parseUnits } from 'viem';
import { LOTTERY_ADDRESS, USDC_ADDRESS, LOTTERY_ABI, USDC_ABI } from '@/lib/contract';
import { formatUSDC } from '@/lib/format';

export function DepositWithdraw() {
  const { address, isConnected } = useAccount();
  const [depositInput, setDepositInput] = useState('');
  const [withdrawInput, setWithdrawInput] = useState('');
  const { writeContractAsync } = useWriteContract();
  const publicClient = usePublicClient();
  const [txHash, setTxHash] = useState<`0x${string}` | undefined>();

  const { data: userBalance } = useReadContract({
    address: LOTTERY_ADDRESS,
    abi: LOTTERY_ABI,
    functionName: 'deposits',
    args: [address!],
    query: { enabled: !!address },
  });

  const { data: userTickets } = useReadContract({
    address: LOTTERY_ADDRESS,
    abi: LOTTERY_ABI,
    functionName: 'getUserTickets',
    args: [address!],
    query: { enabled: !!address },
  });

  const { data: totalTickets } = useReadContract({
    address: LOTTERY_ADDRESS,
    abi: LOTTERY_ABI,
    functionName: 'getTotalTickets',
  });

  const { data: allowance } = useReadContract({
    address: USDC_ADDRESS,
    abi: USDC_ABI,
    functionName: 'allowance',
    args: [address!, LOTTERY_ADDRESS],
    query: { enabled: !!address },
  });

  const { isLoading: isTxPending } = useWaitForTransactionReceipt({ hash: txHash });

  const winProbability =
    userTickets && totalTickets && totalTickets > 0n
      ? ((Number(userTickets) / Number(totalTickets)) * 100).toFixed(2)
      : '0.00';

  async function handleDeposit() {
    if (!depositInput || !address) return;
    const amount = parseUnits(depositInput, 6);

    if ((allowance ?? 0n) < amount) {
      const approveTx = await writeContractAsync({
        address: USDC_ADDRESS,
        abi: USDC_ABI,
        functionName: 'approve',
        args: [LOTTERY_ADDRESS, amount],
      });
      setTxHash(approveTx);
      await publicClient!.waitForTransactionReceipt({ hash: approveTx });
    }

    const depositTx = await writeContractAsync({
      address: LOTTERY_ADDRESS,
      abi: LOTTERY_ABI,
      functionName: 'deposit',
      args: [amount],
    });
    setTxHash(depositTx);
    setDepositInput('');
  }

  async function handleWithdraw() {
    if (!withdrawInput || !address) return;
    const amount = parseUnits(withdrawInput, 6);
    const tx = await writeContractAsync({
      address: LOTTERY_ADDRESS,
      abi: LOTTERY_ABI,
      functionName: 'withdraw',
      args: [amount],
    });
    setTxHash(tx);
    setWithdrawInput('');
  }

  if (!isConnected) {
    return (
      <div className="text-center py-20 text-gray-400">
        Connect your wallet to deposit or withdraw.
      </div>
    );
  }

  return (
    <div className="max-w-lg mx-auto py-12 px-4 space-y-8">
      {/* Stats */}
      <div className="bg-gray-900 rounded-xl p-6 border border-gray-800 space-y-3">
        <Row label="Your Deposit" value={userBalance !== undefined ? formatUSDC(userBalance) : '...'} />
        <Row label="Your Tickets" value={userTickets !== undefined ? Number(userTickets).toLocaleString() : '...'} />
        <Row label="Win Probability" value={`${winProbability}%`} />
      </div>

      {/* Deposit */}
      <section className="bg-gray-900 rounded-xl p-6 border border-gray-800 space-y-4">
        <h2 className="font-semibold text-lg">Deposit USDC</h2>
        <input
          type="number"
          placeholder="Amount (USDC)"
          value={depositInput}
          onChange={(e) => setDepositInput(e.target.value)}
          className="w-full bg-gray-800 rounded-lg px-4 py-3 text-white placeholder-gray-500 focus:outline-none"
        />
        <button
          onClick={handleDeposit}
          disabled={isTxPending || !depositInput}
          className="w-full py-3 bg-indigo-600 hover:bg-indigo-500 disabled:opacity-50 rounded-lg font-semibold"
        >
          {isTxPending ? 'Pending...' : 'Deposit'}
        </button>
      </section>

      {/* Withdraw */}
      <section className="bg-gray-900 rounded-xl p-6 border border-gray-800 space-y-4">
        <h2 className="font-semibold text-lg">Withdraw USDC</h2>
        <p className="text-sm text-yellow-400">
          Warning: withdrawing before the weekly draw forfeits all your accumulated tickets.
        </p>
        <input
          type="number"
          placeholder="Amount (USDC)"
          value={withdrawInput}
          onChange={(e) => setWithdrawInput(e.target.value)}
          className="w-full bg-gray-800 rounded-lg px-4 py-3 text-white placeholder-gray-500 focus:outline-none"
        />
        <button
          onClick={handleWithdraw}
          disabled={isTxPending || !withdrawInput}
          className="w-full py-3 bg-red-700 hover:bg-red-600 disabled:opacity-50 rounded-lg font-semibold"
        >
          {isTxPending ? 'Pending...' : 'Withdraw'}
        </button>
      </section>
    </div>
  );
}

function Row({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex justify-between text-sm">
      <span className="text-gray-400">{label}</span>
      <span className="font-medium">{value}</span>
    </div>
  );
}
