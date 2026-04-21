// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {NoLoseLottery} from "../src/NoLoseLottery.sol";

contract Deploy is Script {
    // Ethereum mainnet Chainlink VRF v2.5
    address constant VRF_COORDINATOR = 0xD7f86b4b8Cae7D942340FF628F82735b7a20893a;
    bytes32 constant KEY_HASH = 0x8077df514608a09f83e4e8d300645594e5d7234665448ba83f51a50f842bd3d9;

    // Ethereum mainnet Aave v3
    address constant AAVE_POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address constant A_USDC = 0x98c23e9D8F34fEfb1B7bd6a91B7Af122a7cd2eB7;

    function run() external {
        uint256 subscriptionId = vm.envUint("CHAINLINK_SUB_ID");

        vm.startBroadcast();

        // Owner = broadcaster (VRFConsumerBaseV2Plus inherits ConfirmedOwner,
        // which sets owner = msg.sender at construction).
        NoLoseLottery lottery = new NoLoseLottery(
            VRF_COORDINATOR,
            KEY_HASH,
            subscriptionId,
            USDC,
            A_USDC,
            AAVE_POOL
        );

        console.log("NoLoseLottery deployed at:", address(lottery));

        vm.stopBroadcast();
    }
}
