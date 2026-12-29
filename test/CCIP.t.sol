// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {CCIPTokenSender} from "../src/CCIPTokenSender.sol";
import {CCIPReceiver} from "../src/CCIPReceiver.sol";
import {MockRouter} from "../src/mocks/MockRouter.sol";
import {MockLinkToken} from "../src/mocks/MockLinkToken.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";
import {Client} from "../src/interfaces/Client.sol";

contract CCIPTest is Test {
    // Example CCIP chain selectors (Sepolia / Avalanche Fuji style values).
    uint64 constant SOURCE_SELECTOR = 16015286601757825753; // Ethereum Sepolia
    uint64 constant DEST_SELECTOR = 14767482510784806043; // Avalanche Fuji
    uint256 constant FEE = 0.01 ether;

    MockRouter router;
    MockLinkToken link;
    MockERC20 token;
    CCIPTokenSender sender;
    CCIPReceiver receiver;

    address owner = address(this);
    address alice = makeAddr("alice");

    function setUp() public {
        router = new MockRouter(SOURCE_SELECTOR);
        router.setFee(FEE);
        router.setChainSupported(DEST_SELECTOR, true);

        link = new MockLinkToken();
        token = new MockERC20("Test Token", "TTK");

        sender = new CCIPTokenSender(address(router), address(link));
        receiver = new CCIPReceiver(address(router));

        sender.allowlistReceiver(DEST_SELECTOR, address(receiver));
        receiver.allowlistSender(SOURCE_SELECTOR, address(sender));

        vm.deal(address(sender), 1 ether);
        link.mint(address(sender), 10 ether);
        token.mint(owner, 1_000 ether);
    }

    // --------------------------------------------------------------
    // Full send -> receive simulation
    // --------------------------------------------------------------

    function testSendMessageNativeFeesDelivered() public {
        bytes32 messageId = sender.sendMessage(DEST_SELECTOR, "Hello CCIP", false);
        assertTrue(messageId != bytes32(0));
        assertEq(receiver.lastMessageId(), messageId);
        assertEq(receiver.lastText(), "Hello CCIP");
        assertEq(receiver.lastSender(), address(sender));
        assertEq(receiver.lastSourceChainSelector(), SOURCE_SELECTOR);
        assertEq(receiver.messagesReceived(), 1);
    }

    function testSendMessageLinkFeesDelivered() public {
        uint256 linkBefore = link.balanceOf(address(sender));
        sender.sendMessage(DEST_SELECTOR, "Paid in LINK", true);
        assertEq(link.balanceOf(address(sender)), linkBefore - FEE);
        assertEq(link.balanceOf(address(router)), FEE);
        assertEq(receiver.lastText(), "Paid in LINK");
    }

    function testNativeFeePaidToRouter() public {
        uint256 senderBefore = address(sender).balance;
        sender.sendMessage(DEST_SELECTOR, "fee check", false);
        assertEq(address(sender).balance, senderBefore - FEE);
        assertEq(address(router).balance, FEE);
    }

    function testTransferTokensCrossChain() public {
        token.approve(address(sender), 100 ether);
        bytes32 messageId = sender.transferTokens(DEST_SELECTOR, address(token), 100 ether, "tokens incoming", false);
        assertTrue(messageId != bytes32(0));
        assertEq(token.balanceOf(address(receiver)), 100 ether);
        assertEq(receiver.receivedTokenAmounts(address(token)), 100 ether);
        assertEq(receiver.lastText(), "tokens incoming");
        assertEq(token.balanceOf(owner), 900 ether);
    }

    function testTransferTokensPayingLinkFees() public {
        token.approve(address(sender), 50 ether);
        sender.transferTokens(DEST_SELECTOR, address(token), 50 ether, "", true);
        assertEq(token.balanceOf(address(receiver)), 50 ether);
        assertEq(link.balanceOf(address(router)), FEE);
    }

    function testGetFeeQuote() public view {
        assertEq(sender.getFee(DEST_SELECTOR, "quote", false), FEE);
        assertEq(sender.getFee(DEST_SELECTOR, "quote", true), FEE);
        assertTrue(router.isChainSupported(DEST_SELECTOR));
        assertFalse(router.isChainSupported(999));
    }

    // --------------------------------------------------------------
    // Allowlist / access control reverts
    // --------------------------------------------------------------

    function testSendToNonAllowlistedChainReverts() public {
        vm.expectRevert(
            abi.encodeWithSelector(CCIPTokenSender.DestinationNotAllowlisted.selector, uint64(999))
        );
        sender.sendMessage(999, "nowhere", false);
    }

    function testRemovedReceiverReverts() public {
        sender.removeReceiver(DEST_SELECTOR);
        vm.expectRevert(
            abi.encodeWithSelector(CCIPTokenSender.DestinationNotAllowlisted.selector, DEST_SELECTOR)
        );
        sender.sendMessage(DEST_SELECTOR, "blocked", false);
    }

    function testOnlyOwnerCanSend() public {
        vm.prank(alice);
        vm.expectRevert(CCIPTokenSender.OnlyOwner.selector);
        sender.sendMessage(DEST_SELECTOR, "not yours", false);
    }

    function testOnlyRouterCanCallCcipReceive() public {
        Client.Any2EVMMessage memory message = Client.Any2EVMMessage({
            messageId: bytes32(uint256(1)),
            sourceChainSelector: SOURCE_SELECTOR,
            sender: abi.encode(address(sender)),
            data: abi.encode("spoofed"),
            destTokenAmounts: new Client.EVMTokenAmount[](0)
        });
        vm.prank(alice);
        vm.expectRevert(CCIPReceiver.OnlyRouter.selector);
        receiver.ccipReceive(message);
    }

    function testReceiverRejectsNonAllowlistedSource() public {
        receiver.removeSender(SOURCE_SELECTOR);
        vm.expectRevert(
            abi.encodeWithSelector(CCIPReceiver.SourceNotAllowlisted.selector, SOURCE_SELECTOR)
        );
        sender.sendMessage(DEST_SELECTOR, "untrusted source", false);
    }

    function testReceiverRejectsWrongSender() public {
        receiver.allowlistSender(SOURCE_SELECTOR, alice); // expect someone else
        vm.expectRevert(
            abi.encodeWithSelector(CCIPReceiver.SenderNotAllowlisted.selector, address(sender))
        );
        sender.sendMessage(DEST_SELECTOR, "wrong sender", false);
    }

    // --------------------------------------------------------------
    // Balance / fee failures and withdrawals
    // --------------------------------------------------------------

    function testInsufficientNativeBalanceReverts() public {
        CCIPTokenSender broke = new CCIPTokenSender(address(router), address(link));
        broke.allowlistReceiver(DEST_SELECTOR, address(receiver));
        vm.expectRevert(
            abi.encodeWithSelector(CCIPTokenSender.NotEnoughBalance.selector, uint256(0), FEE)
        );
        broke.sendMessage(DEST_SELECTOR, "no funds", false);
    }

    function testInsufficientLinkBalanceReverts() public {
        CCIPTokenSender broke = new CCIPTokenSender(address(router), address(link));
        broke.allowlistReceiver(DEST_SELECTOR, address(receiver));
        vm.expectRevert(
            abi.encodeWithSelector(CCIPTokenSender.NotEnoughBalance.selector, uint256(0), FEE)
        );
        broke.sendMessage(DEST_SELECTOR, "no link", true);
    }

    function testWithdrawEthAndLink() public {
        uint256 ownerEthBefore = owner.balance;
        sender.withdraw();
        assertEq(address(sender).balance, 0);
        assertEq(owner.balance, ownerEthBefore + 1 ether);

        sender.withdrawLink();
        assertEq(link.balanceOf(address(sender)), 0);
        assertEq(link.balanceOf(owner), 10 ether);
    }

    function testReceiverWithdrawsReceivedTokens() public {
        token.approve(address(sender), 25 ether);
        sender.transferTokens(DEST_SELECTOR, address(token), 25 ether, "withdraw me", false);
        receiver.withdrawToken(address(token));
        assertEq(token.balanceOf(address(receiver)), 0);
        assertEq(token.balanceOf(owner), 1_000 ether); // 975 left + 25 back
    }

    receive() external payable {}
}
