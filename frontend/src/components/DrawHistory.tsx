'use client';

import { usePublicClient } from 'wagmi';
import { useEffect, useState } from 'react';
import { parseAbiItem } from 'viem';
import { LOTTERY_ADDRESS } from '@/lib/contract';
import { formatUSDC, shortAddress } from '@/lib/format';

interface DrawEvent {
  requestId: bigint;
  winner: string;
  prize: bigint;
  blockNumber: bigint;
  date?: string;
}

export function DrawHistory() {
  const client = usePublicClient();
  const [draws, setDraws] = useState<DrawEvent[]>([]);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    if (!client) return;

    async function fetchDraws() {
      const logs = await client!.getLogs({
        address: LOTTERY_ADDRESS,
        event: parseAbiItem(
          'event DrawCompleted(uint256 indexed requestId, address indexed winner, uint256 prize)'
        ),
        fromBlock: 'earliest',
        toBlock: 'latest',
      });

      const events = await Promise.all(
        logs.map(async (log) => {
          const block = await client!.getBlock({ blockNumber: log.blockNumber });
          return {
            requestId: log.args.requestId!,
            winner: log.args.winner!,
            prize: log.args.prize!,
            blockNumber: log.blockNumber,
            date: new Date(Number(block.timestamp) * 1000).toLocaleDateString('en-US', {
              year: 'numeric', month: 'short', day: 'numeric',
            }),
          };
        })
      );

      setDraws(events.reverse()); // newest first
      setLoading(false);
    }

    fetchDraws();
  }, [client]);

  if (loading) {
    return <p className="text-center py-20 text-gray-400">Loading draw history...</p>;
  }

  if (draws.length === 0) {
    return <p className="text-center py-20 text-gray-400">No draws have occurred yet.</p>;
  }

  return (
    <div className="max-w-2xl mx-auto py-12 px-4">
      <h2 className="text-2xl font-bold mb-6">Draw History</h2>
      <div className="space-y-3">
        {draws.map((draw) => (
          <div
            key={draw.requestId.toString()}
            className="bg-gray-900 rounded-xl p-5 border border-gray-800 flex justify-between items-center"
          >
            <div>
              <p className="text-sm text-gray-400">{draw.date}</p>
              <p className="font-mono text-sm mt-1">{shortAddress(draw.winner)}</p>
            </div>
            <p className="text-lg font-bold text-green-400">{formatUSDC(draw.prize)}</p>
          </div>
        ))}
      </div>
    </div>
  );
}
