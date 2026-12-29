// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Client} from "./Client.sol";

/// @title IRouterClient
/// @notice Local mirror of Chainlink CCIP's IRouterClient interface.
/// @dev On a real deployment this is Chainlink's Router contract on the
///      source chain; here MockRouter implements it for local testing.
interface IRouterClient {
    error UnsupportedDestinationChain(uint64 destChainSelector);
    error InsufficientFeeTokenAmount();
    error InvalidMsgValue();

    /// @notice Returns true if the destination chain selector is supported.
    function isChainSupported(uint64 destChainSelector) external view returns (bool supported);

    /// @notice Returns the fee required to send `message` to `destinationChainSelector`.
    function getFee(uint64 destinationChainSelector, Client.EVM2AnyMessage memory message)
        external
        view
        returns (uint256 fee);

    /// @notice Sends `message` to `destinationChainSelector`, returning the message id.
    /// @dev Fees are paid in native coin (msg.value) when message.feeToken is
    ///      address(0), otherwise the router pulls the fee token (LINK).
    function ccipSend(uint64 destinationChainSelector, Client.EVM2AnyMessage calldata message)
        external
        payable
        returns (bytes32 messageId);
}
