// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.34;

import {Test} from "forge-std/Test.sol";
import {SpellPayload} from "./SpellPayload.sol";

interface SubProxyLike {
    function wards(address account) external view returns (uint256);
    function exec(address target, bytes calldata data) external payable returns (bytes memory);
}

interface StarGuardLike {
    function subProxy() external view returns (address);
    function maxDelay() external view returns (uint256);
    function plot(address addr, bytes32 tag) external;
    function prob() external view returns (bool);
    function exec() external returns (address);
}

abstract contract SpellPayloadForkTest is Test {
    address internal constant SKY_PAUSE_PROXY = 0xBE8E3e3618f7474F8cB1d074A26afFef007E98FB;
    StarGuardLike internal constant TEST_HALO_STARGUARD = StarGuardLike(0x5dc7A3700Dc0508f5E127FA23acd83cc2E1D6056);

    uint256 private immutable forkBlock;
    address private immutable deployedSpell;
    bytes32 private immutable deployedCodehash;
    uint256 private immutable deploymentBlock;

    SpellPayload internal payload;

    constructor(uint256 forkBlock_, address deployedSpell_, bytes32 deployedCodehash_, uint256 deploymentBlock_) {
        forkBlock = forkBlock_;
        deployedSpell = deployedSpell_;
        deployedCodehash = deployedCodehash_;
        deploymentBlock = deploymentBlock_;
    }

    function setUp() public {
        bool useDeployedSpell = deployedSpell != address(0);
        assertTrue(
            useDeployedSpell == (deployedCodehash != bytes32(0)) && useDeployedSpell == (deploymentBlock != 0),
            "Set the deployed payload address, code hash, and block together"
        );
        vm.createSelectFork(vm.envString("ETH_RPC_URL"), useDeployedSpell ? deploymentBlock : forkBlock);

        payload = useDeployedSpell ? SpellPayload(deployedSpell) : deployPayload();
        bytes32 payloadCodehash = address(payload).codehash;
        if (useDeployedSpell) {
            assertEq(payloadCodehash, deployedCodehash, "Deployed payload code hash mismatch");
        } else {
            emit log_named_bytes32("Fresh payload code hash", payloadCodehash);
        }

        setUpSub();

        assertEq(TEST_HALO_STARGUARD.maxDelay(), 7 days, "Unexpected StarGuard plot window");
        assertEq(
            SubProxyLike(TEST_HALO_STARGUARD.subProxy()).wards(address(TEST_HALO_STARGUARD)),
            1,
            "StarGuard is not a SubProxy ward"
        );

        vm.prank(SKY_PAUSE_PROXY);
        TEST_HALO_STARGUARD.plot(address(payload), payloadCodehash);
        assertTrue(TEST_HALO_STARGUARD.prob(), "Halo payload plot is not executable");
    }

    function testDeployedSpellBytecodeMatchesSource() external {
        vm.skip(deployedSpell == address(0));

        SpellPayload freshPayload = deployPayload();
        assertEq(deployedSpell.codehash, address(freshPayload).codehash, "Deployed payload runtime differs from source");
    }

    function deployPayload() internal virtual returns (SpellPayload);
    function setUpSub() internal virtual;
}
