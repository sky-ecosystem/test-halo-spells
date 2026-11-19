// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.34;

import {Test} from "forge-std/Test.sol";
import {SpellPayload} from "./SpellPayload.sol";

interface SubProxyLike {
    function rely(address account) external;
}

interface StarGuardLike {
    function subProxy() external view returns (address);
    function file(bytes32 what, uint256 data) external;
    function plot(address addr, bytes32 tag) external;
    function prob() external view returns (bool);
    function exec() external returns (address);
}

// Call as the Sky PauseProxy on the test fork.
function plotTestHaloPayload(address payload, bytes32 codehash) returns (StarGuardLike starGuard) {
    starGuard = StarGuardLike(0x5dc7A3700Dc0508f5E127FA23acd83cc2E1D6056);

    // TODO: After the November 19, 2026 Core spell casts, move the pinned fork past the cast and remove these two calls.
    starGuard.file("maxDelay", 7 days);
    SubProxyLike(starGuard.subProxy()).rely(address(starGuard));

    starGuard.plot(payload, codehash);
    require(starGuard.prob(), "Halo payload plot is not executable");
}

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
