// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {MockERC20} from "./MockERC20.sol";

/// @notice Mock LINK token used to pay CCIP fees in tests.
/// @dev Real LINK also supports transferAndCall (ERC677); CCIP fees can be
///      paid by approving the Router, which is what this assignment uses.
contract MockLinkToken is MockERC20 {
    constructor() MockERC20("ChainLink Token", "LINK") {}
}
