// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {VRFConsumerBaseV2Plus} from "@chainlink/contracts/src/v0.8/vrf/dev/VRFConsumerBaseV2Plus.sol";
import {VRFV2PlusClient} from "@chainlink/contracts/src/v0.8/vrf/dev/libraries/VRFV2PlusClient.sol";
import {AutomationCompatibleInterface} from "@chainlink/contracts/src/v0.8/automation/interfaces/AutomationCompatibleInterface.sol";
import {IPool} from "./interfaces/IPool.sol";

// VRFConsumerBaseV2Plus inherits ConfirmedOwner, which provides owner(), transferOwnership(),
// and acceptOwnership(). We do NOT also inherit OZ Ownable to avoid conflicts.
contract NoLoseLottery is ReentrancyGuard, VRFConsumerBaseV2Plus, AutomationCompatibleInterface {
    using SafeERC20 for IERC20;

    uint256 private constant PRECISION = 1e18;
    uint256 public constant DRAW_INTERVAL = 7 days;
    uint16 private constant REQUEST_CONFIRMATIONS = 3;
    uint32 private constant CALLBACK_GAS_LIMIT = 2_000_000;
    uint32 private constant NUM_WORDS = 1;

    IERC20 public immutable usdc;
    IERC20 public immutable aUsdc;
    IPool public immutable aavePool;
    bytes32 public immutable keyHash;
    uint256 public immutable subscriptionId;

    // Deposits
    mapping(address => uint256) public deposits;
    uint256 public totalDeposited;
    address[] public depositors;
    mapping(address => uint256) private _depositorIndex; // 1-indexed; 0 = not present

    // Time-weighted ticket accumulator
    uint256 public accumulatedTicketsPerUSDC;
    uint256 public lastAccumulatorUpdate;
    mapping(address => uint256) public ticketSnapshot;
    mapping(address => uint256) public pendingTickets;

    // Draw state
    uint256 public lastDrawTimestamp;
    uint256 public pendingRequestId;

    event Deposited(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event DrawRequested(uint256 indexed requestId);
    event DrawCompleted(uint256 indexed requestId, address indexed winner, uint256 prize);
    event DrawSkipped(uint256 indexed requestId);

    constructor(
        address vrfCoordinator,
        bytes32 _keyHash,
        uint256 _subscriptionId,
        address _usdc,
        address _aUsdc,
        address _aavePool
    ) VRFConsumerBaseV2Plus(vrfCoordinator) {
        keyHash = _keyHash;
        subscriptionId = _subscriptionId;
        usdc = IERC20(_usdc);
        aUsdc = IERC20(_aUsdc);
        aavePool = IPool(_aavePool);
        lastDrawTimestamp = block.timestamp;
        lastAccumulatorUpdate = block.timestamp;
    }

    // ─── Internal helpers ───────────────────────────────────────────────────

    function _updateAccumulator() internal {
        uint256 elapsed = block.timestamp - lastAccumulatorUpdate;
        if (elapsed > 0 && totalDeposited > 0) {
            accumulatedTicketsPerUSDC += elapsed * PRECISION;
        }
        lastAccumulatorUpdate = block.timestamp;
    }

    function _lockPendingTickets(address user) internal {
        uint256 earned = (accumulatedTicketsPerUSDC - ticketSnapshot[user]) * deposits[user] / PRECISION;
        pendingTickets[user] += earned;
        ticketSnapshot[user] = accumulatedTicketsPerUSDC;
    }

    function _removeDepositor(address user) internal {
        uint256 idx = _depositorIndex[user] - 1;
        uint256 lastIdx = depositors.length - 1;
        if (idx != lastIdx) {
            address last = depositors[lastIdx];
            depositors[idx] = last;
            _depositorIndex[last] = idx + 1;
        }
        depositors.pop();
        _depositorIndex[user] = 0;
    }

    // ─── External mutators ──────────────────────────────────────────────────

    function deposit(uint256 amount) external nonReentrant {
        require(amount > 0, "Amount must be > 0");

        _updateAccumulator();
        _lockPendingTickets(msg.sender);

        usdc.safeTransferFrom(msg.sender, address(this), amount);

        if (deposits[msg.sender] == 0) {
            _depositorIndex[msg.sender] = depositors.length + 1;
            depositors.push(msg.sender);
        }

        deposits[msg.sender] += amount;
        totalDeposited += amount;

        usdc.approve(address(aavePool), amount);
        aavePool.supply(address(usdc), amount, address(this), 0);

        emit Deposited(msg.sender, amount);
    }

    function withdraw(uint256 amount) external nonReentrant {
        require(amount > 0, "Amount must be > 0");
        require(deposits[msg.sender] >= amount, "Insufficient balance");

        _updateAccumulator();

        // Any withdrawal forfeits all accumulated tickets
        pendingTickets[msg.sender] = 0;
        ticketSnapshot[msg.sender] = accumulatedTicketsPerUSDC;

        deposits[msg.sender] -= amount;
        totalDeposited -= amount;

        if (deposits[msg.sender] == 0) {
            _removeDepositor(msg.sender);
        }

        aavePool.withdraw(address(usdc), amount, msg.sender);

        emit Withdrawn(msg.sender, amount);
    }

    // ─── View functions ─────────────────────────────────────────────────────

    function getPrizePool() external view returns (uint256) {
        uint256 aUsdcBalance = aUsdc.balanceOf(address(this));
        return aUsdcBalance > totalDeposited ? aUsdcBalance - totalDeposited : 0;
    }

    function getUserTickets(address user) external view returns (uint256) {
        uint256 currentAccumulator = _currentAccumulator();
        return pendingTickets[user]
            + (currentAccumulator - ticketSnapshot[user]) * deposits[user] / PRECISION;
    }

    function getTotalTickets() external view returns (uint256) {
        uint256 currentAccumulator = _currentAccumulator();
        uint256 total = 0;
        uint256 n = depositors.length;
        for (uint256 i = 0; i < n; i++) {
            address d = depositors[i];
            total += pendingTickets[d] + (currentAccumulator - ticketSnapshot[d]) * deposits[d] / PRECISION;
        }
        return total;
    }

    /// @dev Read-only version of _updateAccumulator — does not write state.
    function _currentAccumulator() internal view returns (uint256) {
        if (totalDeposited == 0) return accumulatedTicketsPerUSDC;
        uint256 elapsed = block.timestamp - lastAccumulatorUpdate;
        return accumulatedTicketsPerUSDC + elapsed * PRECISION;
    }

    // ─── AutomationCompatibleInterface ──────────────────────────────────────

    function checkUpkeep(bytes calldata)
        external
        view
        override
        returns (bool upkeepNeeded, bytes memory)
    {
        upkeepNeeded = block.timestamp >= lastDrawTimestamp + DRAW_INTERVAL
            && pendingRequestId == 0;
    }

    function performUpkeep(bytes calldata) external override {
        require(block.timestamp >= lastDrawTimestamp + DRAW_INTERVAL, "Too early");
        require(pendingRequestId == 0, "Draw already pending");

        uint256 requestId = s_vrfCoordinator.requestRandomWords(
            VRFV2PlusClient.RandomWordsRequest({
                keyHash: keyHash,
                subId: subscriptionId,
                requestConfirmations: REQUEST_CONFIRMATIONS,
                callbackGasLimit: CALLBACK_GAS_LIMIT,
                numWords: NUM_WORDS,
                extraArgs: VRFV2PlusClient._argsToBytes(
                    VRFV2PlusClient.ExtraArgsV1({nativePayment: false})
                )
            })
        );

        pendingRequestId = requestId;
        emit DrawRequested(requestId);
    }

    // ─── VRF callback ───────────────────────────────────────────────────────

    function fulfillRandomWords(uint256 requestId, uint256[] calldata randomWords) internal override {
        require(requestId == pendingRequestId, "Unknown request");

        pendingRequestId = 0;
        lastDrawTimestamp = block.timestamp;

        _updateAccumulator();

        uint256 n = depositors.length;
        uint256[] memory ticketCounts = new uint256[](n);
        uint256 totalTickets = 0;

        for (uint256 i = 0; i < n; i++) {
            address d = depositors[i];
            uint256 tickets = pendingTickets[d]
                + (accumulatedTicketsPerUSDC - ticketSnapshot[d]) * deposits[d] / PRECISION;
            ticketCounts[i] = tickets;
            totalTickets += tickets;
        }

        // Reset all ticket state for the next period
        accumulatedTicketsPerUSDC = 0;
        lastAccumulatorUpdate = block.timestamp;
        for (uint256 i = 0; i < n; i++) {
            pendingTickets[depositors[i]] = 0;
            ticketSnapshot[depositors[i]] = 0;
        }

        if (totalTickets == 0) {
            emit DrawSkipped(requestId);
            return;
        }

        // Cumulative sum walk to find winner
        uint256 winnerTicket = randomWords[0] % totalTickets;
        address winner;
        uint256 cumulative = 0;
        for (uint256 i = 0; i < n; i++) {
            cumulative += ticketCounts[i];
            if (winnerTicket < cumulative) {
                winner = depositors[i];
                break;
            }
        }

        uint256 prize = aUsdc.balanceOf(address(this)) - totalDeposited;
        if (prize > 0 && winner != address(0)) {
            aavePool.withdraw(address(usdc), prize, winner);
            emit DrawCompleted(requestId, winner, prize);
        }
    }
}
