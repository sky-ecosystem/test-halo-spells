// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.34;

import {Test} from "forge-std/Test.sol";

import {INFATHaloController} from "diamond-pau/src/facets/nfat-halo/INFATHaloController.sol";
import {IAccessControls} from "diamond-pau/src/interfaces/IAccessControls.sol";
import {IALMProxy} from "diamond-pau/src/interfaces/IALMProxy.sol";
import {IController} from "diamond-pau/src/interfaces/IController.sol";
import {IEnumerableIntegrations} from "diamond-pau/src/interfaces/IEnumerableIntegrations.sol";
import {IRateLimits} from "diamond-pau/src/interfaces/IRateLimits.sol";
import {BeaconConfig} from "diamond-pau/src/libraries/BeaconConfig.sol";
import {NFATFacility} from "nfat/src/NFATFacility.sol";
import {IAdministeredAgent} from "pau-administered-agent/src/interfaces/IAdministeredAgent.sol";

import {
    TestHaloEthereum_20261203,
    TEST_HALO_SUBPROXY,
    PAU_BEACON,
    OSERO_ALM_PROXY,
    USDS,
    PAS_CONFIGURATOR,
    TEST_HALO_CONTROLLER,
    TEST_HALO_ACCESS_CONTROLS,
    TEST_HALO_RATE_LIMITS,
    TEST_HALO_ALM_PROXY,
    TEST_HALO_AGENT,
    TEST_HALO_NFAT_FACET,
    NFAT_FACILITY,
    NFAT_FACILITY_DEPLOYER,
    SOTER_RELAYER,
    NFAT_FACILITY_FREEZER,
    TEST_HALO_AGENT_REVOKER
} from "./TestHaloEthereum_20261203.sol";

interface SubProxyLike {
    function exec(address target, bytes calldata args) external payable returns (bytes memory out);
}

contract TestHaloEthereum_20261203_ForkTest is Test {
    uint256 internal constant FORK_BLOCK = 26451291;
    address internal constant SKY_PAUSE_PROXY = 0xBE8E3e3618f7474F8cB1d074A26afFef007E98FB;
    bytes32 internal constant DEFAULT_ADMIN_ROLE = bytes32(0);
    bytes32 internal constant ALLOCATOR_ROLE = keccak256("ALLOCATOR_ROLE");
    TestHaloEthereum_20261203 internal payload;

    function setUp() public {
        vm.createSelectFork(vm.envString("ETH_RPC_URL"), FORK_BLOCK);
        payload = new TestHaloEthereum_20261203();

        vm.prank(SKY_PAUSE_PROXY);
        BeaconConfig.setNFATHaloIntegration(PAU_BEACON, TEST_HALO_NFAT_FACET);
        assertTrue(payload.isExecutable(), "Pilot prerequisites missing at the fork block");
    }

    function test_ExecuteInitializesPilot() external {
        NFATFacility facility = NFATFacility(NFAT_FACILITY);
        assertEq(facility.wards(NFAT_FACILITY_DEPLOYER), 0);
        assertEq(facility.deposits(OSERO_ALM_PROXY), 0);

        vm.prank(SKY_PAUSE_PROXY);
        SubProxyLike(TEST_HALO_SUBPROXY).exec(address(payload), abi.encodeCall(TestHaloEthereum_20261203.execute, ()));

        assertFalse(payload.isExecutable(), "Initialized payload is still executable");
        _assertPau(BeaconConfig.buildNFATHaloIntegration(TEST_HALO_NFAT_FACET));
        _assertAgent();
        _assertRateLimits();
        _assertFacility();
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
