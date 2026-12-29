// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title Client
/// @notice Local mirror of Chainlink CCIP's `Client` library structs.
/// @dev These structs mirror the definitions in Chainlink's CCIP contracts
///      (chainlink-ccip/contracts/libraries/Client.sol) so this assignment
///      can be built and tested locally without network dependencies.
///      On a real deployment the same structs are used with Chainlink's
///      Router contract deployed on each chain.
library Client {
    /// @notice A token and amount pair for cross-chain token transfers.
    struct EVMTokenAmount {
        address token; // token address on the relevant chain
        uint256 amount; // amount of tokens
    }

    /// @notice Message sent from an EVM chain to any chain via CCIP.
    struct EVM2AnyMessage {
        bytes receiver; // abi.encode(address) of receiver on destination chain
        bytes data; // arbitrary data payload
        EVMTokenAmount[] tokenAmounts; // tokens to transfer
        bytes extraArgs; // extra arguments (e.g. gas limit), abi-encoded
        address feeToken; // address(0) = pay fees in native coin, else ERC20 (LINK)
    }

    /// @notice Message delivered to an EVM chain from any chain via CCIP.
    struct Any2EVMMessage {
        bytes32 messageId; // unique CCIP message id
        uint64 sourceChainSelector; // CCIP chain selector of the source chain
        bytes sender; // abi.encode(address) of sender on source chain
        bytes data; // arbitrary data payload
        EVMTokenAmount[] destTokenAmounts; // tokens delivered on this chain
    }

    /// @notice Extra args tag for EVM chains (mirrors Chainlink's constant).
    bytes4 internal constant EVM_EXTRA_ARGS_V1_TAG = 0x97a657c9;

    struct EVMExtraArgsV1 {
        uint256 gasLimit;
    }

    /// @notice Encode extra args the way Chainlink CCIP expects.
    function _argsToBytes(EVMExtraArgsV1 memory extraArgs) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(EVM_EXTRA_ARGS_V1_TAG, extraArgs);
    }
}
