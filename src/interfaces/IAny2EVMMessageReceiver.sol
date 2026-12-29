// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Client} from "./Client.sol";

/// @title IAny2EVMMessageReceiver
/// @notice Local mirror of Chainlink CCIP's receiver interface.
/// @dev Only the Chainlink Router on the destination chain may call ccipReceive.
interface IAny2EVMMessageReceiver {
    function ccipReceive(Client.Any2EVMMessage calldata message) external;
}
