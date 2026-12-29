// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Client} from "./interfaces/Client.sol";
import {IRouterClient} from "./interfaces/IRouterClient.sol";
import {IERC20} from "./interfaces/IERC20.sol";

/// @title CCIPTokenSender
/// @notice Sends cross-chain messages and token transfers via Chainlink CCIP.
/// @dev Fees can be paid in native coin (ETH) or LINK. Destination chains
///      and receiver addresses must be allowlisted by the owner first,
///      following Chainlink's recommended sender pattern. On a real
///      deployment `router` is Chainlink's Router on the source chain and
///      `linkToken` is the real LINK token; locally both are mocks.
contract CCIPTokenSender {
    address public owner;
    IRouterClient public router;
    IERC20 public linkToken;

    /// @notice destinationChainSelector => allowlisted receiver address
    mapping(uint64 => address) public allowlistedReceivers;

    event MessageSent(
        bytes32 indexed messageId,
        uint64 indexed destinationChainSelector,
        address receiver,
        string text,
        address feeToken,
        uint256 fees
    );
    event TokensSent(
        bytes32 indexed messageId,
        uint64 indexed destinationChainSelector,
        address receiver,
        address token,
        uint256 amount,
        address feeToken,
        uint256 fees
    );
    event ReceiverAllowlisted(uint64 indexed destinationChainSelector, address receiver);
    event ReceiverRemoved(uint64 indexed destinationChainSelector);
    event Withdrawn(address indexed to, uint256 amount);
    event LinkWithdrawn(address indexed to, uint256 amount);

    error OnlyOwner();
    error DestinationNotAllowlisted(uint64 destinationChainSelector);
    error NotEnoughBalance(uint256 currentBalance, uint256 calculatedFees);
    error NothingToWithdraw();
    error TransferFailed();

    modifier onlyOwner() {
        if (msg.sender != owner) revert OnlyOwner();
        _;
    }

    constructor(address _router, address _linkToken) {
        owner = msg.sender;
        router = IRouterClient(_router);
        linkToken = IERC20(_linkToken);
    }

    receive() external payable {}

    // ------------------------------------------------------------------
    // Allowlist management
    // ------------------------------------------------------------------

    /// @notice Allowlist a receiver contract on a destination chain.
    function allowlistReceiver(uint64 destinationChainSelector, address receiver) external onlyOwner {
        allowlistedReceivers[destinationChainSelector] = receiver;
        emit ReceiverAllowlisted(destinationChainSelector, receiver);
    }

    /// @notice Remove a destination chain from the allowlist.
    function removeReceiver(uint64 destinationChainSelector) external onlyOwner {
        delete allowlistedReceivers[destinationChainSelector];
        emit ReceiverRemoved(destinationChainSelector);
    }

    // ------------------------------------------------------------------
    // Fee quote
    // ------------------------------------------------------------------

    /// @notice Quote the CCIP fee for a text message to a destination chain.
    /// @param payFeesInLink true = fee quoted in LINK, false = in native coin.
    function getFee(uint64 destinationChainSelector, string calldata text, bool payFeesInLink)
        external
        view
        returns (uint256)
    {
        address receiver = allowlistedReceivers[destinationChainSelector];
        if (receiver == address(0)) revert DestinationNotAllowlisted(destinationChainSelector);
        Client.EVM2AnyMessage memory message = _buildMessage(receiver, text, new Client.EVMTokenAmount[](0), payFeesInLink);
        return router.getFee(destinationChainSelector, message);
    }

    // ------------------------------------------------------------------
    // Sending
    // ------------------------------------------------------------------

    /// @notice Send a text message cross-chain, paying fees in native coin or LINK.
    /// @dev This contract must hold enough ETH (native fees) or LINK.
    function sendMessage(uint64 destinationChainSelector, string calldata text, bool payFeesInLink)
        external
        onlyOwner
        returns (bytes32 messageId)
    {
        address receiver = allowlistedReceivers[destinationChainSelector];
        if (receiver == address(0)) revert DestinationNotAllowlisted(destinationChainSelector);

        Client.EVM2AnyMessage memory message =
            _buildMessage(receiver, text, new Client.EVMTokenAmount[](0), payFeesInLink);
        uint256 fees = router.getFee(destinationChainSelector, message);

        if (payFeesInLink) {
            if (fees > linkToken.balanceOf(address(this))) {
                revert NotEnoughBalance(linkToken.balanceOf(address(this)), fees);
            }
            linkToken.approve(address(router), fees);
            messageId = router.ccipSend(destinationChainSelector, message);
        } else {
            if (fees > address(this).balance) revert NotEnoughBalance(address(this).balance, fees);
            messageId = router.ccipSend{value: fees}(destinationChainSelector, message);
        }

        emit MessageSent(
            messageId, destinationChainSelector, receiver, text, payFeesInLink ? address(linkToken) : address(0), fees
        );
    }

    /// @notice Transfer ERC20 tokens cross-chain (with an optional text payload).
    /// @dev Tokens are pulled from the caller, who must approve this contract
    ///      first; this contract then approves the Router to pull them.
    ///      Fees are paid from this contract's ETH or LINK balance.
    function transferTokens(
        uint64 destinationChainSelector,
        address token,
        uint256 amount,
        string calldata text,
        bool payFeesInLink
    ) external onlyOwner returns (bytes32 messageId) {
        address receiver = allowlistedReceivers[destinationChainSelector];
        if (receiver == address(0)) revert DestinationNotAllowlisted(destinationChainSelector);

        Client.EVMTokenAmount[] memory tokenAmounts = new Client.EVMTokenAmount[](1);
        tokenAmounts[0] = Client.EVMTokenAmount({token: token, amount: amount});

        Client.EVM2AnyMessage memory message = _buildMessage(receiver, text, tokenAmounts, payFeesInLink);
        uint256 fees = router.getFee(destinationChainSelector, message);

        // Pull tokens from the caller and approve the Router to take them.
        require(IERC20(token).transferFrom(msg.sender, address(this), amount), "CCIPTokenSender: token pull failed");
        IERC20(token).approve(address(router), amount);

        if (payFeesInLink) {
            if (fees > linkToken.balanceOf(address(this))) {
                revert NotEnoughBalance(linkToken.balanceOf(address(this)), fees);
            }
            linkToken.approve(address(router), fees);
            messageId = router.ccipSend(destinationChainSelector, message);
        } else {
            if (fees > address(this).balance) revert NotEnoughBalance(address(this).balance, fees);
            messageId = router.ccipSend{value: fees}(destinationChainSelector, message);
        }

        emit TokensSent(
            messageId,
            destinationChainSelector,
            receiver,
            token,
            amount,
            payFeesInLink ? address(linkToken) : address(0),
            fees
        );
    }

    // ------------------------------------------------------------------
    // Withdrawals
    // ------------------------------------------------------------------

    /// @notice Withdraw all native coin held by this contract to the owner.
    function withdraw() external onlyOwner {
        uint256 amount = address(this).balance;
        if (amount == 0) revert NothingToWithdraw();
        (bool ok,) = payable(owner).call{value: amount}("");
        if (!ok) revert TransferFailed();
        emit Withdrawn(owner, amount);
    }

    /// @notice Withdraw all LINK held by this contract to the owner.
    function withdrawLink() external onlyOwner {
        uint256 amount = linkToken.balanceOf(address(this));
        if (amount == 0) revert NothingToWithdraw();
        if (!linkToken.transfer(owner, amount)) revert TransferFailed();
        emit LinkWithdrawn(owner, amount);
    }

    // ------------------------------------------------------------------
    // Internal
    // ------------------------------------------------------------------

    function _buildMessage(
        address receiver,
        string calldata text,
        Client.EVMTokenAmount[] memory tokenAmounts,
        bool payFeesInLink
    ) internal view returns (Client.EVM2AnyMessage memory) {
        return Client.EVM2AnyMessage({
            receiver: abi.encode(receiver),
            data: abi.encode(text),
            tokenAmounts: tokenAmounts,
            extraArgs: Client._argsToBytes(Client.EVMExtraArgsV1({gasLimit: 200_000})),
            feeToken: payFeesInLink ? address(linkToken) : address(0)
        });
    }
}
