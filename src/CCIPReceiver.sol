// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Client} from "./interfaces/Client.sol";
import {IAny2EVMMessageReceiver} from "./interfaces/IAny2EVMMessageReceiver.sol";
import {IERC20} from "./interfaces/IERC20.sol";

/// @title CCIPReceiver
/// @notice Receives cross-chain messages and token transfers via Chainlink CCIP.
/// @dev Only the Chainlink Router on this (destination) chain may call
///      `ccipReceive`. Source chains and sender addresses must be
///      allowlisted by the owner, following Chainlink's recommended
///      receiver pattern. Locally the MockRouter plays the Router role.
contract CCIPReceiver is IAny2EVMMessageReceiver {
    address public owner;
    address public router;

    /// @notice sourceChainSelector => allowlisted sender address
    mapping(uint64 => address) public allowlistedSenders;

    bytes32 public lastMessageId;
    string public lastText;
    address public lastSender;
    uint64 public lastSourceChainSelector;
    uint256 public messagesReceived;
    /// @notice token => total amount received via CCIP
    mapping(address => uint256) public receivedTokenAmounts;

    event MessageReceived(
        bytes32 indexed messageId,
        uint64 indexed sourceChainSelector,
        address sender,
        string text,
        address token,
        uint256 tokenAmount
    );
    event SenderAllowlisted(uint64 indexed sourceChainSelector, address sender);
    event SenderRemoved(uint64 indexed sourceChainSelector);
    event TokensWithdrawn(address indexed token, address indexed to, uint256 amount);

    error OnlyOwner();
    error OnlyRouter();
    error SourceNotAllowlisted(uint64 sourceChainSelector);
    error SenderNotAllowlisted(address sender);
    error NothingToWithdraw();
    error TransferFailed();

    modifier onlyOwner() {
        if (msg.sender != owner) revert OnlyOwner();
        _;
    }

    modifier onlyRouter() {
        if (msg.sender != router) revert OnlyRouter();
        _;
    }

    constructor(address _router) {
        owner = msg.sender;
        router = _router;
    }

    receive() external payable {}

    // ------------------------------------------------------------------
    // Allowlist management
    // ------------------------------------------------------------------

    /// @notice Allowlist a sender contract on a source chain.
    function allowlistSender(uint64 sourceChainSelector, address sender) external onlyOwner {
        allowlistedSenders[sourceChainSelector] = sender;
        emit SenderAllowlisted(sourceChainSelector, sender);
    }

    /// @notice Remove a source chain from the allowlist.
    function removeSender(uint64 sourceChainSelector) external onlyOwner {
        delete allowlistedSenders[sourceChainSelector];
        emit SenderRemoved(sourceChainSelector);
    }

    // ------------------------------------------------------------------
    // CCIP entry point
    // ------------------------------------------------------------------

    /// @notice Called by the Router when a CCIP message arrives.
    /// @dev Validates the source chain and sender against the allowlist,
    ///      stores the latest message, and tracks received token amounts.
    ///      Delivered tokens are already in this contract's balance.
    function ccipReceive(Client.Any2EVMMessage calldata message) external onlyRouter {
        address expectedSender = allowlistedSenders[message.sourceChainSelector];
        if (expectedSender == address(0)) revert SourceNotAllowlisted(message.sourceChainSelector);

        address sender = abi.decode(message.sender, (address));
        if (sender != expectedSender) revert SenderNotAllowlisted(sender);

        string memory text = message.data.length > 0 ? abi.decode(message.data, (string)) : "";

        lastMessageId = message.messageId;
        lastText = text;
        lastSender = sender;
        lastSourceChainSelector = message.sourceChainSelector;
        messagesReceived++;

        address token = address(0);
        uint256 tokenAmount = 0;
        for (uint256 i = 0; i < message.destTokenAmounts.length; i++) {
            receivedTokenAmounts[message.destTokenAmounts[i].token] += message.destTokenAmounts[i].amount;
            token = message.destTokenAmounts[i].token;
            tokenAmount = message.destTokenAmounts[i].amount;
        }

        emit MessageReceived(message.messageId, message.sourceChainSelector, sender, text, token, tokenAmount);
    }

    /// @notice Withdraw tokens received via CCIP to the owner.
    function withdrawToken(address token) external onlyOwner {
        uint256 amount = IERC20(token).balanceOf(address(this));
        if (amount == 0) revert NothingToWithdraw();
        if (!IERC20(token).transfer(owner, amount)) revert TransferFailed();
        emit TokensWithdrawn(token, owner, amount);
    }
}
