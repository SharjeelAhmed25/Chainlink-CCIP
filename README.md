# Chain Link CCIP – Solidity Assignment

**Technologies Used:** Solidity, Foundry (Forge), forge-std, Chainlink CCIP

## Project Description

This project implements cross-chain messaging and token transfers using Chainlink CCIP (Cross-Chain Interoperability Protocol). A `CCIPTokenSender` contract on the source chain builds CCIP messages and sends them through the CCIP Router, paying fees in either native coin (ETH) or LINK, while a `CCIPReceiver` contract on the destination chain receives them via `ccipReceive`. Both sides use allowlists — the sender only sends to allowlisted destination chains/receivers, and the receiver only accepts messages from allowlisted source chains/senders — following Chainlink's recommended security pattern.

> **Note on interfaces and mocks:** The interfaces in `src/interfaces/` (`IRouterClient`, `IAny2EVMMessageReceiver`, and the `Client` library structs `EVM2AnyMessage`, `Any2EVMMessage`, `EVMTokenAmount`) mirror Chainlink CCIP's official interfaces so the project builds and tests locally with no network dependencies. `MockRouter` (plus `MockLinkToken` / `MockERC20`) is **for local testing only** — it simulates cross-chain delivery in a single transaction. A real deployment uses Chainlink's Router contract on each chain: deploy the sender with the source chain's Router and LINK addresses, deploy the receiver with the destination chain's Router address, then allowlist each side using the CCIP chain selectors.

## Key Features

- **CCIPTokenSender** — owner-controlled sender with destination chain/receiver allowlist, `getFee` fee quotes, `sendMessage` for cross-chain text messages, and `transferTokens` for cross-chain ERC20 transfers (pulls tokens from the caller and approves the Router).
- **Fee payment in native ETH or LINK** — `feeToken = address(0)` pays in native coin, otherwise the Router pulls LINK; balances are checked before sending.
- **CCIPReceiver** — only the Router can call `ccipReceive`; validates source chain selector and sender against an allowlist, stores the last message ID/text/sender, tracks received token amounts, and emits `MessageReceived`.
- **MockRouter** — implements `IRouterClient` (`ccipSend`, `getFee`, `isChainSupported`) with a configurable fee; on `ccipSend` it collects the fee, pulls tokens, and delivers an `Any2EVMMessage` to the destination receiver, simulating the full cross-chain flow locally.
- **Withdrawals** — owner can withdraw ETH and LINK from the sender and received tokens from the receiver.

## Project Structure

```
src/
  CCIPTokenSender.sol        # Sends messages/tokens via CCIP Router
  CCIPReceiver.sol           # Receives messages via ccipReceive
  interfaces/
    Client.sol               # CCIP message structs (mirrors Chainlink)
    IRouterClient.sol        # Router interface (mirrors Chainlink)
    IAny2EVMMessageReceiver.sol
    IERC20.sol               # Minimal ERC20 interface
  mocks/
    MockRouter.sol           # Local CCIP Router simulation (testing only)
    MockLinkToken.sol        # Mock LINK for fee payment
    MockERC20.sol            # Mock token for cross-chain transfers
test/
  CCIP.t.sol                 # Foundry tests
script/
  Deploy.s.sol               # Local/demo deployment script
```

## Testing

Tested with Foundry. All **16 tests passed**, covering the full send → receive simulation, fee payment in native ETH vs LINK, cross-chain token transfers, fee quotes, allowlist reverts (non-allowlisted destination, removed receiver, untrusted source, wrong sender), the only-router check on `ccipReceive`, insufficient-balance reverts, and ETH/LINK/token withdrawals.

## How to Run

```bash
forge build
forge test -vv
```

Deploy locally (mock setup) with:

```bash
forge script script/Deploy.s.sol
```
