// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Client} from "../interfaces/Client.sol";
import {IRouterClient} from "../interfaces/IRouterClient.sol";
import {IAny2EVMMessageReceiver} from "../interfaces/IAny2EVMMessageReceiver.sol";
import {IERC20} from "../interfaces/IERC20.sol";

/// @title MockRouter
/// @notice Local stand-in for Chainlink's CCIP Router, for testing only.
/// @dev Real CCIP delivery happens across two chains: the Router on the
///      source chain emits the message, Chainlink's off-chain network
///      (DON) verifies and executes it, and the Router on the destination
///      chain calls `ccipReceive` on the receiver. This mock collapses
///      that into a single local transaction: on `ccipSend` it collects
///      the fee, pulls any tokens, and immediately delivers an
///      Any2EVMMessage to the registered destination receiver.
///      Never deploy this on a real network — real deployments use
///      Chainlink's Router contract on each chain.
contract MockRouter is IRouterClient {
    uint256 public fee; // flat fee, in native coin or LINK depending on feeToken
    uint64 public sourceChainSelector; // selector reported to receivers
    uint256 public nonce;

    mapping(uint64 => bool) public supportedChains;
    /// @dev destChainSelector => receiver address the mock delivers to.
    ///      In tests the receiver named in the message is used if no
    ///      override is registered.
    mapping(uint64 => address) public destinationReceivers;

    event MessageSent(bytes32 indexed messageId, uint64 indexed destChainSelector, address sender, uint256 fee);
    event FeeSet(uint256 fee);
    event ChainSupportSet(uint64 indexed chainSelector, bool supported);

    constructor(uint64 _sourceChainSelector) {
        sourceChainSelector = _sourceChainSelector;
    }

    function setFee(uint256 _fee) external {
        fee = _fee;
        emit FeeSet(_fee);
    }

    function setChainSupported(uint64 chainSelector, bool supported) external {
        supportedChains[chainSelector] = supported;
        emit ChainSupportSet(chainSelector, supported);
    }

    function registerDestinationReceiver(uint64 destChainSelector, address receiver) external {
        destinationReceivers[destChainSelector] = receiver;
    }

    function isChainSupported(uint64 destChainSelector) external view returns (bool) {
        return supportedChains[destChainSelector];
    }

    function getFee(uint64 destinationChainSelector, Client.EVM2AnyMessage memory)
        external
        view
        returns (uint256)
    {
        if (!supportedChains[destinationChainSelector]) {
            revert UnsupportedDestinationChain(destinationChainSelector);
        }
        return fee;
    }

    function ccipSend(uint64 destinationChainSelector, Client.EVM2AnyMessage calldata message)
        external
        payable
        returns (bytes32 messageId)
    {
        if (!supportedChains[destinationChainSelector]) {
            revert UnsupportedDestinationChain(destinationChainSelector);
        }

        // Collect the fee: native coin via msg.value, or LINK via transferFrom.
        if (message.feeToken == address(0)) {
            if (msg.value < fee) revert InsufficientFeeTokenAmount();
        } else {
            if (msg.value != 0) revert InvalidMsgValue();
            require(
                IERC20(message.feeToken).transferFrom(msg.sender, address(this), fee),
                "MockRouter: fee transfer failed"
            );
        }

        // Pull transferred tokens from the sender (who approved this router).
        for (uint256 i = 0; i < message.tokenAmounts.length; i++) {
            require(
                IERC20(message.tokenAmounts[i].token)
                    .transferFrom(msg.sender, address(this), message.tokenAmounts[i].amount),
                "MockRouter: token transfer failed"
            );
        }

        messageId = keccak256(abi.encodePacked(block.chainid, msg.sender, nonce++));
        emit MessageSent(messageId, destinationChainSelector, msg.sender, fee);

        // Simulate cross-chain delivery to the destination receiver.
        address receiver = destinationReceivers[destinationChainSelector];
        if (receiver == address(0)) {
            receiver = abi.decode(message.receiver, (address));
        }
        if (receiver != address(0) && receiver.code.length > 0) {
            // Forward the tokens to the receiver, as CCIP would on delivery.
            for (uint256 i = 0; i < message.tokenAmounts.length; i++) {
                require(
                    IERC20(message.tokenAmounts[i].token).transfer(receiver, message.tokenAmounts[i].amount),
                    "MockRouter: token delivery failed"
                );
            }
            Client.Any2EVMMessage memory delivered = Client.Any2EVMMessage({
                messageId: messageId,
                sourceChainSelector: sourceChainSelector,
                sender: abi.encode(msg.sender),
                data: message.data,
                destTokenAmounts: message.tokenAmounts
            });
            IAny2EVMMessageReceiver(receiver).ccipReceive(delivered);
        }
    }

    receive() external payable {}
}
