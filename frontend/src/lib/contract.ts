import { parseAbi } from 'viem';

export const LOTTERY_ADDRESS = process.env.NEXT_PUBLIC_LOTTERY_ADDRESS as `0x${string}`;
export const USDC_ADDRESS = process.env.NEXT_PUBLIC_USDC_ADDRESS as `0x${string}`;

export const LOTTERY_ABI = parseAbi([
  'function deposit(uint256 amount) external',
  'function withdraw(uint256 amount) external',
  'function deposits(address) external view returns (uint256)',
  'function totalDeposited() external view returns (uint256)',
  'function getPrizePool() external view returns (uint256)',
  'function getUserTickets(address user) external view returns (uint256)',
  'function getTotalTickets() external view returns (uint256)',
  'function lastDrawTimestamp() external view returns (uint256)',
  'function DRAW_INTERVAL() external view returns (uint256)',
  'event Deposited(address indexed user, uint256 amount)',
  'event Withdrawn(address indexed user, uint256 amount)',
  'event DrawCompleted(uint256 indexed requestId, address indexed winner, uint256 prize)',
  'event DrawSkipped(uint256 indexed requestId)',
]);

export const USDC_ABI = parseAbi([
  'function approve(address spender, uint256 amount) external returns (bool)',
  'function allowance(address owner, address spender) external view returns (uint256)',
  'function balanceOf(address) external view returns (uint256)',
]);
