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

abstract contract SpellPayloadForkTest is Test {
    address internal constant SKY_PAUSE_PROXY = 0xBE8E3e3618f7474F8cB1d074A26afFef007E98FB;
    StarGuardLike internal constant TEST_HALO_STARGUARD = StarGuardLike(0x5dc7A3700Dc0508f5E127FA23acd83cc2E1D6056);
    SpellPayload internal payload;

    function setUp() public {
        address deployedSpell = this.DEPLOYED_SPELL();
        bytes32 deployedCodehash = this.DEPLOYED_SPELL_CODEHASH();
        uint256 deploymentBlock = this.DEPLOYED_SPELL_BLOCK();
        bool useDeployedSpell = deployedSpell != address(0);
        assertTrue(
            useDeployedSpell == (deployedCodehash != bytes32(0)) && useDeployedSpell == (deploymentBlock != 0),
            "Set the deployed payload address, code hash, and block together"
        );
        vm.createSelectFork(vm.envString("ETH_RPC_URL"), useDeployedSpell ? deploymentBlock : this.FORK_BLOCK());

        payload = useDeployedSpell ? SpellPayload(deployedSpell) : deployPayload();
        bytes32 payloadCodehash = address(payload).codehash;
        if (useDeployedSpell) {
            assertEq(payloadCodehash, deployedCodehash, "Deployed payload code hash mismatch");
        } else {
            emit log_named_bytes32("Fresh payload code hash", payloadCodehash);
        }

        setUpSub();

        vm.startPrank(SKY_PAUSE_PROXY);
        // TODO: After the November 19, 2026 Core spell casts, move the pinned fork past the cast and remove these two calls.
        TEST_HALO_STARGUARD.file("maxDelay", 7 days);
        SubProxyLike(TEST_HALO_STARGUARD.subProxy()).rely(address(TEST_HALO_STARGUARD));

        TEST_HALO_STARGUARD.plot(address(payload), payloadCodehash);
        vm.stopPrank();
        assertTrue(TEST_HALO_STARGUARD.prob(), "Halo payload plot is not executable");
    }

    function DEPLOYED_SPELL() external pure virtual returns (address) {
        return address(0);
    }

    function DEPLOYED_SPELL_CODEHASH() external pure virtual returns (bytes32) {
        return bytes32(0);
    }

    function DEPLOYED_SPELL_BLOCK() external pure virtual returns (uint256) {
        return 0;
    }

    function FORK_BLOCK() external pure virtual returns (uint256);
    function deployPayload() internal virtual returns (SpellPayload);
    function setUpSub() internal virtual;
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
