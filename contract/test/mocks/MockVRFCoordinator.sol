// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {VRFV2PlusClient} from "@chainlink/contracts/src/v0.8/vrf/dev/libraries/VRFV2PlusClient.sol";
import {VRFConsumerBaseV2Plus} from "@chainlink/contracts/src/v0.8/vrf/dev/VRFConsumerBaseV2Plus.sol";

/// @dev Minimal coordinator stub — only implements requestRandomWords.
///      Tests use vm.prank(address(this)) + rawFulfillRandomWords to inject randomness.
contract MockVRFCoordinator {
    uint256 private _nextRequestId = 1;

    function requestRandomWords(VRFV2PlusClient.RandomWordsRequest calldata)
        external
        returns (uint256 requestId)
    {
        return _nextRequestId++;
    }

    /// @dev Call this from tests to simulate the VRF callback.
    function fulfillRandomWords(address consumer, uint256 requestId, uint256[] memory words) external {
        VRFConsumerBaseV2Plus(consumer).rawFulfillRandomWords(requestId, words);
    }
}
