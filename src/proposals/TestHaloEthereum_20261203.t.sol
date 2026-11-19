// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.34;

import {Test} from "forge-std/Test.sol";

import {INFATHaloController} from "diamond-pau/src/facets/nfat-halo/INFATHaloController.sol";
import {IAccessControls} from "diamond-pau/src/interfaces/IAccessControls.sol";
import {IALMProxy} from "diamond-pau/src/interfaces/IALMProxy.sol";
import {IBeacon} from "diamond-pau/src/interfaces/IBeacon.sol";
import {IController} from "diamond-pau/src/interfaces/IController.sol";
import {IEnumerableIntegrations} from "diamond-pau/src/interfaces/IEnumerableIntegrations.sol";
import {IRateLimits} from "diamond-pau/src/interfaces/IRateLimits.sol";
import {BeaconConfig} from "diamond-pau/src/libraries/BeaconConfig.sol";
import {NFATFacility} from "nfat/src/NFATFacility.sol";
import {IAdministeredAgent} from "pau-administered-agent/src/interfaces/IAdministeredAgent.sol";

import {SpellPayload} from "../SpellPayload.sol";
import {TestHaloEthereum_20261203, TestHaloEthereum_20261203Config} from "./TestHaloEthereum_20261203.sol";

interface StarGuardLike {
    function subProxy() external view returns (address);
    function wards(address account) external view returns (uint256);
    function maxDelay() external view returns (uint256);
    function file(bytes32 what, uint256 data) external;
    function plot(address payload, bytes32 tag) external;
    function spellData() external view returns (address payload, bytes32 tag, uint256 deadline);
    function prob() external view returns (bool);
    function exec() external returns (address payload);
}

interface SubProxyLike {
    function wards(address account) external view returns (uint256);
    function rely(address account) external;
}

contract DelegateHarness {
    function run(SpellPayload payload) external {
        // The test supplies the freshly deployed payload.
        // forge-lint: disable-next-line(controlled-delegatecall)
        (bool ok, bytes memory result) = address(payload).delegatecall(abi.encodeCall(SpellPayload.execute, ()));
        if (!ok) {
            assembly ("memory-safe") {
                revert(add(result, 0x20), mload(result))
            }
        }
    }
}

contract TestHaloEthereum_20261203_GuardTest is Test, TestHaloEthereum_20261203Config {
    TestHaloEthereum_20261203 internal payload;

    function setUp() public {
        vm.chainId(1);
        payload = new TestHaloEthereum_20261203();
        vm.etch(TEST_HALO_SUBPROXY, address(new DelegateHarness()).code);

        IEnumerableIntegrations.Config memory unregistered =
            IEnumerableIntegrations.Config({facet: address(0), wires: new IEnumerableIntegrations.Wire[](0)});
        vm.mockCall(
            PAU_BEACON,
            abi.encodeCall(IEnumerableIntegrations.getConfig, (BeaconConfig.NFAT_HALO_INTEGRATION)),
            abi.encode(unregistered)
        );
    }

    function test_UnregisteredHaloIntegrationBlocksExecution() external {
        assertFalse(payload.isExecutable());
        vm.expectRevert(TestHaloEthereum_20261203.PilotNotReady.selector);
        DelegateHarness(TEST_HALO_SUBPROXY).run(payload);
    }
}

abstract contract TestHaloEthereum_20261203_ForkTestBase is Test, TestHaloEthereum_20261203Config {
    address internal constant TEST_HALO_STARGUARD = 0x5dc7A3700Dc0508f5E127FA23acd83cc2E1D6056;
    address internal constant SKY_PAUSE_PROXY = 0xBE8E3e3618f7474F8cB1d074A26afFef007E98FB;
    bytes32 internal constant DEFAULT_ADMIN_ROLE = bytes32(0);
    bytes32 internal constant ALLOCATOR_ROLE = keccak256("ALLOCATOR_ROLE");

    function _executeViaStarGuard(bytes32 expectedPayloadHash) internal {
        StarGuardLike starGuard = StarGuardLike(TEST_HALO_STARGUARD);
        (address plotted, bytes32 plottedTag, uint256 deadline) = starGuard.spellData();
        assertTrue(plotted != address(0), "Missing Halo payload plot");
        assertEq(plottedTag, expectedPayloadHash, "Plot hash differs from the reviewed build");
        assertEq(plotted.codehash, expectedPayloadHash);

        IEnumerableIntegrations.Integration memory expected =
            BeaconConfig.buildNFATHaloIntegration(TEST_HALO_NFAT_FACET);
        assertEq(
            keccak256(abi.encode(IBeacon(PAU_BEACON).getConfig(expected.id))),
            keccak256(abi.encode(expected.config)),
            "Core must register the expected NFAT Halo facet and selector wiring"
        );

        TestHaloEthereum_20261203 payload = TestHaloEthereum_20261203(plotted);
        assertTrue(payload.isExecutable(), "Pilot prerequisites missing at the fork block");
        NFATFacility facility = NFATFacility(NFAT_FACILITY);
        assertEq(facility.wards(NFAT_FACILITY_DEPLOYER), 0);
        assertEq(facility.deposits(OSERO_ALM_PROXY), 0);

        SubProxyLike subProxy = SubProxyLike(TEST_HALO_SUBPROXY);
        assertEq(starGuard.subProxy(), TEST_HALO_SUBPROXY, "StarGuard points to another SubProxy");
        assertEq(starGuard.wards(SKY_PAUSE_PROXY), 1, "PauseProxy lacks StarGuard authorization");
        assertEq(subProxy.wards(TEST_HALO_STARGUARD), 1, "StarGuard lacks SubProxy authorization");
        assertEq(starGuard.maxDelay(), 7 days, "Unexpected StarGuard plot window");
        assertGe(deadline, block.timestamp);
        assertLe(deadline, block.timestamp + 7 days);
        assertTrue(starGuard.prob());

        address executor = makeAddr("permissionless executor");
        assertEq(starGuard.wards(executor), 0);
        assertEq(subProxy.wards(executor), 0);
        vm.prank(executor);
        assertEq(starGuard.exec(), address(payload));

        // forge-lint: disable-next-line(unused-return)
        (plotted,,) = starGuard.spellData();
        assertEq(plotted, address(0));
        assertFalse(starGuard.prob());
        assertEq(starGuard.wards(SKY_PAUSE_PROXY), 1);
        assertEq(subProxy.wards(TEST_HALO_STARGUARD), 1);
        assertFalse(payload.isExecutable(), "Initialized payload is still executable");

        _assertPau(expected);
        _assertAgent();
        _assertRateLimits();
        _assertFacility();
    }

    function _assertPau(IEnumerableIntegrations.Integration memory expected) internal view {
        IController controller = IController(TEST_HALO_CONTROLLER);
        assertEq(controller.accessControls(), TEST_HALO_ACCESS_CONTROLS);
        assertEq(controller.beacon(), PAU_BEACON);
        assertEq(controller.proxy(), TEST_HALO_ALM_PROXY);
        assertEq(controller.rateLimits(), TEST_HALO_RATE_LIMITS);
        assertEq(controller.integrations().length, 1);
        assertEq(keccak256(abi.encode(controller.getConfig(expected.id))), keccak256(abi.encode(expected.config)));
        bytes4[] memory callSelectors = new bytes4[](expected.config.wires.length);
        for (uint256 i; i < callSelectors.length; ++i) {
            callSelectors[i] = expected.config.wires[i].callSelector;
        }
        IEnumerableIntegrations.Dispatch[] memory dispatches = controller.getDispatches(callSelectors);
        for (uint256 i; i < dispatches.length; ++i) {
            assertEq(dispatches[i].facet, TEST_HALO_NFAT_FACET);
            assertEq(dispatches[i].delegateSelector, expected.config.wires[i].delegateSelector);
        }

        IAccessControls accessControls = IAccessControls(TEST_HALO_ACCESS_CONTROLS);
        IALMProxy almProxy = IALMProxy(TEST_HALO_ALM_PROXY);
        IRateLimits rateLimits = IRateLimits(TEST_HALO_RATE_LIMITS);
        assertTrue(accessControls.hasRole(DEFAULT_ADMIN_ROLE, TEST_HALO_SUBPROXY));
        assertTrue(accessControls.hasRole(DEFAULT_ADMIN_ROLE, PAS_CONFIGURATOR));
        assertEq(accessControls.getRoleMemberCount(DEFAULT_ADMIN_ROLE), 2);
        assertEq(accessControls.getRoleAdmin(DEFAULT_ADMIN_ROLE), DEFAULT_ADMIN_ROLE);
        assertEq(accessControls.getRoleAdmin(ALLOCATOR_ROLE), DEFAULT_ADMIN_ROLE);
        assertTrue(rateLimits.hasRole(DEFAULT_ADMIN_ROLE, TEST_HALO_SUBPROXY));
        assertTrue(rateLimits.hasRole(DEFAULT_ADMIN_ROLE, PAS_CONFIGURATOR));
        assertEq(rateLimits.getRoleMemberCount(DEFAULT_ADMIN_ROLE), 2);
        assertTrue(almProxy.hasRole(DEFAULT_ADMIN_ROLE, TEST_HALO_SUBPROXY));
        assertEq(almProxy.getRoleMemberCount(DEFAULT_ADMIN_ROLE), 1);
        assertTrue(almProxy.hasRole(almProxy.CONTROLLER(), TEST_HALO_CONTROLLER));
        assertEq(almProxy.getRoleMemberCount(almProxy.CONTROLLER()), 1);
        assertTrue(rateLimits.hasRole(rateLimits.CONTROLLER(), TEST_HALO_CONTROLLER));
        assertEq(rateLimits.getRoleMemberCount(rateLimits.CONTROLLER()), 1);

        assertTrue(accessControls.hasRole(ALLOCATOR_ROLE, TEST_HALO_AGENT));
        assertFalse(accessControls.hasRole(ALLOCATOR_ROLE, SOTER_RELAYER));
        assertEq(accessControls.getRoleMemberCount(ALLOCATOR_ROLE), 1);
    }

    function _assertAgent() internal view {
        IAdministeredAgent agent = IAdministeredAgent(TEST_HALO_AGENT);
        assertTrue(agent.getIsAdmin(TEST_HALO_SUBPROXY));
        assertEq(agent.adminCount(), 1);
        assertTrue(agent.getIsActor(SOTER_RELAYER));
        assertEq(agent.actorCount(), 1);
        assertTrue(agent.getIsRevoker(TEST_HALO_AGENT_REVOKER));
        assertEq(agent.revokerCount(), 1);
        assertEq(agent.grantorCount(), 0);
    }

    function _assertRateLimits() internal view {
        INFATHaloController controller = INFATHaloController(TEST_HALO_CONTROLLER);
        assertEq(controller.nfatHalo_getMaxAnnualGrowthRate(NFAT_FACILITY), 0.2e18);

        bytes32 issueKey = keccak256(abi.encode(keccak256("LIMIT_NFAT_HALO_ISSUE"), NFAT_FACILITY, OSERO_ALM_PROXY));
        bytes32 repayPrincipalKey =
            keccak256(abi.encode(keccak256("LIMIT_NFAT_HALO_REPAY_PRINCIPAL"), USDS, NFAT_FACILITY));
        bytes32 repayInterestKey =
            keccak256(abi.encode(keccak256("LIMIT_NFAT_HALO_REPAY_INTEREST"), USDS, NFAT_FACILITY));

        assertEq(controller.nfatHalo_getIssueRateLimitKey(NFAT_FACILITY, OSERO_ALM_PROXY), issueKey);
        assertEq(controller.nfatHalo_getRepayPrincipalRateLimitKey(NFAT_FACILITY, USDS), repayPrincipalKey);
        assertEq(controller.nfatHalo_getRepayInterestRateLimitKey(NFAT_FACILITY, USDS), repayInterestKey);
        _assertFullBucket(issueKey, 5_000_000e18);
        _assertFullBucket(repayPrincipalKey, 5_000_000e18);
        _assertFullBucket(repayInterestKey, 1_000_000e18);
    }

    function _assertFullBucket(bytes32 key, uint256 capacity) internal view {
        IRateLimits rateLimits = IRateLimits(TEST_HALO_RATE_LIMITS);
        IRateLimits.RateLimitData memory data = rateLimits.getRateLimitData(key);
        assertEq(data.maxAmount, capacity);
        assertEq(data.slope, uint256(1_000_000e18) / 1 days);
        assertEq(data.lastAmount, capacity);
        assertEq(data.lastUpdated, block.timestamp);
        assertEq(rateLimits.getCurrentRateLimit(key), capacity);
    }

    function _assertFacility() internal view {
        NFATFacility facility = NFATFacility(NFAT_FACILITY);
        assertEq(address(facility.gem()), USDS);
        assertEq(facility.name(), "Pilot Test Allocation");
        assertEq(facility.symbol(), "$PTA");
        assertEq(facility.recipient(), TEST_HALO_ALM_PROXY);
        assertEq(facility.buds(TEST_HALO_ALM_PROXY), 1);
        assertEq(facility.wards(TEST_HALO_SUBPROXY), 1);
        assertEq(facility.wards(NFAT_FACILITY_DEPLOYER), 0);
        assertEq(facility.cops(NFAT_FACILITY_FREEZER), 1);
        assertEq(facility.deposits(OSERO_ALM_PROXY), 0);
        assertEq(address(facility.identityNetwork()), address(0));
        assertEq(facility.baseURI(), "");
        assertFalse(facility.stopped());
    }
}

contract TestHaloEthereum_20261203_ForkTest_Rehearsal is TestHaloEthereum_20261203_ForkTestBase {
    uint256 internal constant REHEARSAL_FORK_BLOCK = 26451291;
    TestHaloEthereum_20261203 internal payload;

    function setUp() public {
        vm.createSelectFork(vm.envString("ETH_RPC_URL"), REHEARSAL_FORK_BLOCK);
        payload = new TestHaloEthereum_20261203();

        // Stage the pending Core actions on the fork.
        vm.startPrank(SKY_PAUSE_PROXY);
        SubProxyLike(TEST_HALO_SUBPROXY).rely(TEST_HALO_STARGUARD);
        StarGuardLike(TEST_HALO_STARGUARD).file("maxDelay", 7 days);
        BeaconConfig.setNFATHaloIntegration(PAU_BEACON, TEST_HALO_NFAT_FACET);
        StarGuardLike(TEST_HALO_STARGUARD).plot(address(payload), address(payload).codehash);
        vm.stopPrank();
    }

    function test_MainnetFork_RehearsesPilotViaStarGuard() external {
        _executeViaStarGuard(address(payload).codehash);
    }

    function test_DirectExecutionReverts() external {
        assertTrue(payload.isExecutable());
        vm.expectRevert(bytes("PAUInit/not-access-controls-admin"));
        payload.execute();
    }

    function test_ReadinessRejectsExistingControllerIntegration() external {
        vm.mockCall(
            TEST_HALO_CONTROLLER,
            abi.encodeCall(IEnumerableIntegrations.integrations, ()),
            abi.encode(new IEnumerableIntegrations.Integration[](1))
        );
        assertFalse(payload.isExecutable());
    }

    function test_ReadinessRejectsChangedAllocatorRoleAdmin() external {
        vm.mockCall(
            TEST_HALO_ACCESS_CONTROLS,
            abi.encodeWithSignature("getRoleAdmin(bytes32)", ALLOCATOR_ROLE),
            abi.encode(keccak256("OTHER_ADMIN_ROLE"))
        );
        assertFalse(payload.isExecutable());
    }

    function test_ReadinessRejectsActiveAgent() external {
        vm.mockCall(TEST_HALO_AGENT, abi.encodeCall(IAdministeredAgent.actorCount, ()), abi.encode(uint256(1)));
        assertFalse(payload.isExecutable());
    }

    function test_ReadinessRejectsConfiguredFacilityBaseUri() external {
        vm.mockCall(NFAT_FACILITY, abi.encodeWithSignature("baseURI()"), abi.encode("ipfs://metadata"));
        assertFalse(payload.isExecutable());
    }
}

contract TestHaloEthereum_20261203_ForkTest_CorePlot is TestHaloEthereum_20261203_ForkTestBase {
    bytes32 internal expectedPayloadHash;

    function setUp() public {
        uint256 forkBlock = vm.envOr("MAINNET_FORK_BLOCK", uint256(0));
        bytes32 forkTx = vm.envOr("MAINNET_FORK_TX_HASH", bytes32(0));
        vm.skip(forkBlock == 0 && forkTx == bytes32(0));

        string memory rpc = vm.envString("ETH_RPC_URL");
        if (forkTx == bytes32(0)) {
            vm.createSelectFork(rpc, forkBlock);
        } else {
            vm.createSelectFork(rpc, forkTx);
        }
        expectedPayloadHash = address(new TestHaloEthereum_20261203()).codehash;
    }

    function test_MainnetFork_ExecutesCorePlottedPayload() external {
        _executeViaStarGuard(expectedPayloadHash);
    }
}
