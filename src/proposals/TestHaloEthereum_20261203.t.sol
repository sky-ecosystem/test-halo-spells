// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.34;

import {INFATHaloController} from "diamond-pau/src/facets/nfat-halo/INFATHaloController.sol";
import {IAccessControls} from "diamond-pau/src/interfaces/IAccessControls.sol";
import {IALMProxy} from "diamond-pau/src/interfaces/IALMProxy.sol";
import {IController} from "diamond-pau/src/interfaces/IController.sol";
import {IEnumerableIntegrations} from "diamond-pau/src/interfaces/IEnumerableIntegrations.sol";
import {IRateLimits} from "diamond-pau/src/interfaces/IRateLimits.sol";
import {BeaconConfig} from "diamond-pau/src/libraries/BeaconConfig.sol";
import {NFATFacility} from "nfat/src/NFATFacility.sol";
import {IAdministeredAgent} from "pau-administered-agent/src/interfaces/IAdministeredAgent.sol";
import {IERC20} from "forge-std/interfaces/IERC20.sol";

import {SpellPayload} from "../SpellPayload.sol";
import {SpellPayloadForkTest, SubProxyLike} from "../SpellPayload.t.sol";
import {TestHaloEthereum_20261203} from "./TestHaloEthereum_20261203.sol";

contract TestHaloEthereum_20261203_ForkTest is SpellPayloadForkTest {
    uint256 internal constant FORK_BLOCK = 26478359;
    // https://eips.ethereum.org/EIPS/eip-7825
    uint256 internal constant MAX_TRANSACTION_GAS = 16_777_216;
    address internal constant DEPLOYED_SPELL = 0x55Bfa6B09875F79Be68FFaDd3135ec4C8eB1C4f4;
    bytes32 internal constant DEPLOYED_SPELL_CODEHASH =
        0xa0e4500b3667f19ac759f7d9006c6ba21a4d87f6a5a120fb70cddff0f55bc5cb;
    uint256 internal constant DEPLOYED_SPELL_BLOCK = 26537017;

    address internal constant TEST_HALO_SUBPROXY = 0xF12Be1673758f8fBC275755401774Ec45C80c0F0;
    address internal constant PAU_BEACON = 0x829dC2b7E94B1954F0764E573f2E0d45Afa28199;
    address internal constant OSERO_ALM_PROXY = 0x6d370e359e9cbd0Fd35Bb38fAF705D84238CB884;
    address internal constant USDS = 0xdC035D45d973E3EC169d2276DDab16f1e407384F;
    address internal constant PAS_CONFIGURATOR = 0xb7E61Df6CAb0A51E9A5dab1A7DD3f942dDe5b929;

    address internal constant TEST_HALO_CONTROLLER = 0x37F628D95ceC5aDA038A1cca734573dbcb79d1cB;
    address internal constant TEST_HALO_ACCESS_CONTROLS = 0x241c83227a30D5C28Ab8641F99B2708ffb8B11e7;
    address internal constant TEST_HALO_RATE_LIMITS = 0x372d6D3f411039B2341203EAB3CCC89D799aC0AE;
    address internal constant TEST_HALO_ALM_PROXY = 0xBEE5C2E8436e9834e6890A528E5B294D93b2Eec7;
    address internal constant TEST_HALO_AGENT = 0x1BbfC98a7d11E007CFA4119f8014Df42A4D55577;
    address internal constant TEST_HALO_NFAT_FACET = 0xFB0b4Ff6507d57a0ac7BD10b53C1F2De827F87C1;
    address internal constant NFAT_FACILITY = 0x02Cb9629B0806b11202C59433eCe4e664C521128;
    address internal constant NFAT_FACILITY_DEPLOYER = 0x548DAc55f260AA4631F589Cb2fe72b5E9E4C93Dc;
    address internal constant SOTER_RELAYER = 0xfc6C70F76143565989385aB6B7F5acFa351c04e5;
    address internal constant NFAT_FACILITY_FREEZER = 0xAc18FBCA42aC8cE3A22a5B057c88A877AAB38DFd;
    address internal constant TEST_HALO_AGENT_REVOKER = NFAT_FACILITY_FREEZER;

    bytes32 internal constant DEFAULT_ADMIN_ROLE = bytes32(0);
    bytes32 internal constant ALLOCATOR_ROLE = keccak256("ALLOCATOR_ROLE");

    constructor() SpellPayloadForkTest(FORK_BLOCK, DEPLOYED_SPELL, DEPLOYED_SPELL_CODEHASH, DEPLOYED_SPELL_BLOCK) {}

    function deployPayload() internal override returns (SpellPayload) {
        return new TestHaloEthereum_20261203();
    }

    function setUpSub() internal override {
        // The Core spell that authorizes this Test Halo spell in StarGuard will also register the NFAT Halo
        // integration on the Beacon. Register it here for pre-cast forks. Remove this setup once the fork
        // includes that Core cast.
        vm.prank(SKY_PAUSE_PROXY);
        BeaconConfig.setNFATHaloIntegration(PAU_BEACON, TEST_HALO_NFAT_FACET);
    }

    function testExecuteInitializesPilot() external {
        NFATFacility facility = NFATFacility(NFAT_FACILITY);
        assertEq(facility.wards(NFAT_FACILITY_DEPLOYER), 0);
        assertEq(facility.deposits(OSERO_ALM_PROXY), 0);

        // A direct StarGuard.exec() transaction uses 21,000 base gas plus four nonzero selector bytes.
        uint256 intrinsicGas = 21_064;
        vm.prank(makeAddr("keeper"));
        uint256 gasBefore = gasleft();
        address executed = TEST_HALO_STARGUARD.exec{gas: MAX_TRANSACTION_GAS - intrinsicGas}();
        uint256 execGas = gasBefore - gasleft();
        emit log_named_uint("StarGuard.exec gas", execGas);
        emit log_named_uint("EIP-7825 transaction gas cap", MAX_TRANSACTION_GAS);
        assertLe(execGas + intrinsicGas, MAX_TRANSACTION_GAS, "StarGuard execution exceeds the transaction gas cap");
        assertEq(executed, address(payload));

        assertFalse(payload.isExecutable(), "Initialized payload is still executable");
        _assertPau(BeaconConfig.buildNFATHaloIntegration(TEST_HALO_NFAT_FACET));
        _assertAgent();
        _assertRateLimits();
        _assertFacility();
    }

    function testOpeningRoundTrip() external {
        vm.prank(makeAddr("keeper"));
        assertEq(TEST_HALO_STARGUARD.exec(), address(payload));

        NFATFacility facility = NFATFacility(NFAT_FACILITY);
        IERC20 usds = IERC20(USDS);
        INFATHaloController controller = INFATHaloController(TEST_HALO_CONTROLLER);
        IAdministeredAgent agent = IAdministeredAgent(TEST_HALO_AGENT);
        uint256 principal = 1_000_000e18;
        uint256 interest = 100e18;
        uint256 tokenId = 1;
        uint256 oseroBalance = usds.balanceOf(OSERO_ALM_PROXY);
        uint256 haloBalance = usds.balanceOf(TEST_HALO_ALM_PROXY);
        uint256 facilityBalance = usds.balanceOf(NFAT_FACILITY);

        // Seed the Osero ALMProxy and exercise its Facility calls directly on the fork.
        deal(USDS, OSERO_ALM_PROXY, oseroBalance + principal + interest);
        vm.startPrank(OSERO_ALM_PROXY);
        assertTrue(usds.approve(NFAT_FACILITY, principal + 1_000e18));
        facility.subscribe(principal, "");
        facility.withdraw(1_000e18);
        facility.subscribe(1_000e18, "");
        vm.stopPrank();
        assertEq(facility.deposits(OSERO_ALM_PROXY), principal);

        vm.prank(SOTER_RELAYER);
        agent.call(
            TEST_HALO_CONTROLLER,
            abi.encodeCall(controller.nfatHalo_issue, (NFAT_FACILITY, OSERO_ALM_PROXY, tokenId, principal))
        );
        assertEq(facility.ownerOf(tokenId), OSERO_ALM_PROXY);
        assertEq(facility.deposits(OSERO_ALM_PROXY), 0);
        assertEq(usds.balanceOf(TEST_HALO_ALM_PROXY), haloBalance + principal);
        assertEq(controller.nfatHalo_getCurrentMaxOutstandingInterest(NFAT_FACILITY, tokenId), 0);

        skip(4 hours + 23 minutes);
        assertGe(controller.nfatHalo_getCurrentMaxOutstandingInterest(NFAT_FACILITY, tokenId), interest);
        vm.prank(OSERO_ALM_PROXY);
        assertTrue(usds.transfer(TEST_HALO_ALM_PROXY, interest));
        vm.prank(SOTER_RELAYER);
        agent.call(
            TEST_HALO_CONTROLLER, abi.encodeCall(controller.nfatHalo_repayInterest, (NFAT_FACILITY, tokenId, interest))
        );
        assertEq(facility.collectable(tokenId), interest);
        vm.prank(OSERO_ALM_PROXY);
        facility.collect(tokenId, interest);
        assertEq(usds.balanceOf(OSERO_ALM_PROXY), oseroBalance + interest);

        vm.prank(SOTER_RELAYER);
        agent.call(
            TEST_HALO_CONTROLLER,
            abi.encodeCall(controller.nfatHalo_repayPrincipal, (NFAT_FACILITY, tokenId, principal))
        );
        assertEq(facility.collectable(tokenId), principal);
        vm.prank(OSERO_ALM_PROXY);
        facility.collect(tokenId, principal);

        (bool issued, uint256 outstandingPrincipal,,) = controller.nfatHalo_getPosition(NFAT_FACILITY, tokenId);
        assertTrue(issued);
        assertEq(outstandingPrincipal, 0);
        assertEq(facility.ownerOf(tokenId), OSERO_ALM_PROXY);
        assertEq(facility.collectable(tokenId), 0);
        assertEq(usds.balanceOf(OSERO_ALM_PROXY), oseroBalance + principal + interest);
        assertEq(usds.balanceOf(TEST_HALO_ALM_PROXY), haloBalance);
        assertEq(usds.balanceOf(NFAT_FACILITY), facilityBalance);
    }

    function testAgentRevokerBlocksRelayerIssuance() external {
        vm.prank(makeAddr("keeper"));
        assertEq(TEST_HALO_STARGUARD.exec(), address(payload));

        IAdministeredAgent agent = IAdministeredAgent(TEST_HALO_AGENT);
        vm.prank(TEST_HALO_AGENT_REVOKER);
        agent.removeActor(SOTER_RELAYER);
        assertFalse(agent.getIsActor(SOTER_RELAYER));

        vm.expectRevert(IAdministeredAgent.NotActor.selector);
        vm.prank(SOTER_RELAYER);
        agent.call(
            TEST_HALO_CONTROLLER,
            abi.encodeCall(INFATHaloController.nfatHalo_issue, (NFAT_FACILITY, OSERO_ALM_PROXY, 1, 1e18))
        );
    }

    function testFacilityFreezerBlocksSubscriptions() external {
        vm.prank(makeAddr("keeper"));
        assertEq(TEST_HALO_STARGUARD.exec(), address(payload));

        NFATFacility facility = NFATFacility(NFAT_FACILITY);
        deal(USDS, OSERO_ALM_PROXY, 1e18);
        vm.prank(OSERO_ALM_PROXY);
        assertTrue(IERC20(USDS).approve(NFAT_FACILITY, 1e18));

        vm.prank(NFAT_FACILITY_FREEZER);
        facility.stop();
        assertTrue(facility.stopped());

        vm.expectRevert(bytes("NFATFacility/stopped"));
        vm.prank(OSERO_ALM_PROXY);
        facility.subscribe(1e18, "");
        assertEq(facility.deposits(OSERO_ALM_PROXY), 0);
    }

    function testReadinessRejectsExistingControllerIntegration() external {
        vm.mockCall(
            TEST_HALO_CONTROLLER,
            abi.encodeCall(IEnumerableIntegrations.integrations, ()),
            abi.encode(new IEnumerableIntegrations.Integration[](1))
        );
        assertFalse(payload.isExecutable());
    }

    function testReadinessRejectsChangedAllocatorRoleAdmin() external {
        vm.mockCall(
            TEST_HALO_ACCESS_CONTROLS,
            abi.encodeWithSignature("getRoleAdmin(bytes32)", ALLOCATOR_ROLE),
            abi.encode(keccak256("OTHER_ADMIN_ROLE"))
        );
        assertFalse(payload.isExecutable());
    }

    function testReadinessAndInitRejectExistingAllocator() external {
        vm.prank(TEST_HALO_SUBPROXY);
        IAccessControls(TEST_HALO_ACCESS_CONTROLS).grantRole(ALLOCATOR_ROLE, makeAddr("unexpectedAllocator"));
        _assertInitializerRejects();
    }

    function testReadinessRejectsActiveAgent() external {
        vm.prank(TEST_HALO_SUBPROXY);
        IAdministeredAgent(TEST_HALO_AGENT).addActor(makeAddr("unexpectedActor"));
        _assertInitializerRejects();
    }

    function testReadinessRejectsConfiguredFacilityBaseUri() external {
        vm.prank(TEST_HALO_SUBPROXY);
        NFATFacility(NFAT_FACILITY).file("baseURI", "ipfs://metadata");
        _assertInitializerRejects();
    }

    function _assertInitializerRejects() internal {
        assertFalse(TEST_HALO_STARGUARD.prob());

        // Call through SubProxy directly to test execution without StarGuard's readiness check.
        vm.expectCall(TEST_HALO_CONTROLLER, abi.encodeCall(IController.accessControls, ()));
        vm.expectRevert(bytes("SubProxy/delegatecall-error"));
        vm.prank(address(TEST_HALO_STARGUARD));
        SubProxyLike(TEST_HALO_SUBPROXY).exec(address(payload), abi.encodeCall(SpellPayload.execute, ()));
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
        _assertFullBucket(issueKey, 5_000_000e18, uint256(1_000_000e18) / 1 days);
        _assertFullBucket(repayPrincipalKey, 50_000_000e18, uint256(50_000_000e18) / 1 days);
        _assertFullBucket(repayInterestKey, 1_000_000e18, uint256(1_000_000e18) / 1 days);
    }

    function _assertFullBucket(bytes32 key, uint256 capacity, uint256 slope) internal view {
        IRateLimits rateLimits = IRateLimits(TEST_HALO_RATE_LIMITS);
        IRateLimits.RateLimitData memory data = rateLimits.getRateLimitData(key);
        assertEq(data.maxAmount, capacity);
        assertEq(data.slope, slope);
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
