// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.34;

import {Test} from "forge-std/Test.sol";
import {SpellPayload} from "./SpellPayload.sol";

contract PayloadExample is SpellPayload {
    bool public ran;

    function execute() external override {
        ran = true;
    }
}

contract SpellPayloadTest is Test {
    function test_DefaultExecutableAndExecuteEntryPoint() public {
        PayloadExample example = new PayloadExample();
        SpellPayload payload = SpellPayload(address(example));
        assertTrue(payload.isExecutable());
        payload.execute();
        assertTrue(example.ran());
    }
}
