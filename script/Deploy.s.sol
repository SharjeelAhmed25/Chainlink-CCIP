// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {CCIPTokenSender} from "../src/CCIPTokenSender.sol";
import {CCIPReceiver} from "../src/CCIPReceiver.sol";
import {MockRouter} from "../src/mocks/MockRouter.sol";
import {MockLinkToken} from "../src/mocks/MockLinkToken.sol";

/// @notice Local/demo deployment using MockRouter + MockLinkToken.
/// @dev For a real cross-chain deployment, deploy CCIPTokenSender on the
///      source chain with Chainlink's Router + LINK addresses for that
///      chain, deploy CCIPReceiver on the destination chain with that
///      chain's Router address, then allowlist each side. Router/LINK
///      addresses and chain selectors are listed in Chainlink's CCIP docs.
contract Deploy is Script {
    uint64 constant SOURCE_SELECTOR = 16015286601757825753; // Ethereum Sepolia
    uint64 constant DEST_SELECTOR = 14767482510784806043; // Avalanche Fuji

    function run() external {
        vm.startBroadcast();

        MockRouter router = new MockRouter(SOURCE_SELECTOR);
        router.setFee(0.01 ether);
        router.setChainSupported(DEST_SELECTOR, true);

        MockLinkToken link = new MockLinkToken();
        CCIPTokenSender sender = new CCIPTokenSender(address(router), address(link));
        CCIPReceiver receiver = new CCIPReceiver(address(router));

        sender.allowlistReceiver(DEST_SELECTOR, address(receiver));
        receiver.allowlistSender(SOURCE_SELECTOR, address(sender));

        vm.stopBroadcast();

        console.log("MockRouter:", address(router));
        console.log("MockLinkToken:", address(link));
        console.log("CCIPTokenSender:", address(sender));
        console.log("CCIPReceiver:", address(receiver));
    }
}
