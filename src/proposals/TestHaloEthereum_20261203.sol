// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.34;

import {PAUInit, PAUInstance} from "diamond-pau/deploy/PAUInit.sol";
import {INFATHaloController} from "diamond-pau/src/facets/nfat-halo/INFATHaloController.sol";
import {IAccessControls} from "diamond-pau/src/interfaces/IAccessControls.sol";
import {IBeacon} from "diamond-pau/src/interfaces/IBeacon.sol";
import {IController} from "diamond-pau/src/interfaces/IController.sol";
import {IEnumerableIntegrations} from "diamond-pau/src/interfaces/IEnumerableIntegrations.sol";
import {IRateLimits} from "diamond-pau/src/interfaces/IRateLimits.sol";
import {BeaconConfig} from "diamond-pau/src/libraries/BeaconConfig.sol";
import {NFATInit, NFATConfig} from "nfat/deploy/NFATInit.sol";
import {NFATFacility} from "nfat/src/NFATFacility.sol";
import {PASAuthorizeInPAU} from "pas/deploy/PASAuthorizeInPAU.sol";
import {
    AdministeredAgentInit,
    AdministeredAgentInitParams
} from "pau-administered-agent/deploy/AdministeredAgentInit.sol";
import {IAdministeredAgent} from "pau-administered-agent/src/interfaces/IAdministeredAgent.sol";

import {SpellPayload} from "../SpellPayload.sol";

/// @notice Initializes the Test NFAT Facility and its Diamond PAU for Test Halo
/// and grants the PAS Configurator DEFAULT_ADMIN_ROLE on Test Halo AccessControls and RateLimits.
/// @custom:scope https://forum.skyeco.com/t/technical-scope-for-the-test-halo-launch-and-nfat-facility-initialization/28543#p-108221-proposed-actions-12
contract TestHaloEthereum_20261203 is SpellPayload {
    error PilotNotReady();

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

    // Maximum annual growth rate for the Test NFAT Facility in the Atlas.
    // https://github.com/sky-ecosystem/next-gen-atlas/blob/b5ac084dcd79f3259a8e631f002e69ef7052c606/content/A.1%20-%20The-Governance-Scope.md#L6730-L6732
    uint256 internal constant MAX_ANNUAL_GROWTH_RATE = 0.2e18;

    // Phase 1 issuance and fixed interest repayment limits in the Atlas.
    // https://github.com/sky-ecosystem/next-gen-atlas/blob/b5ac084dcd79f3259a8e631f002e69ef7052c606/content/A.1%20-%20The-Governance-Scope.md#L6704-L6710
    // https://github.com/sky-ecosystem/next-gen-atlas/blob/b5ac084dcd79f3259a8e631f002e69ef7052c606/content/A.1%20-%20The-Governance-Scope.md#L6723-L6728
    uint256 internal constant ISSUE_MAX = 5_000_000e18;
    uint256 internal constant REPAY_INTEREST_MAX = 1_000_000e18;
    uint256 internal constant REFILL_RATE = uint256(1_000_000e18) / 1 days;

    // Principal repayment capacity and refill from the Atlas.
    // https://github.com/sky-ecosystem/next-gen-atlas/blob/b5ac084dcd79f3259a8e631f002e69ef7052c606/content/A.1%20-%20The-Governance-Scope.md#L6716-L6721
    uint256 internal constant REPAY_PRINCIPAL_MAX = 50_000_000e18;
    uint256 internal constant REPAY_PRINCIPAL_REFILL_RATE = uint256(50_000_000e18) / 1 days;

    // PAUInit defines both role IDs. DEFAULT_ADMIN_ROLE is the OpenZeppelin AccessControl zero role.
    // https://github.com/sky-ecosystem/diamond-pau/blob/b0b7efd0d56f83b4543381750283fb77c718d3e5/deploy/PAUInit.sol#L74-L75
    bytes32 internal constant DEFAULT_ADMIN_ROLE = bytes32(0);
    bytes32 internal constant ALLOCATOR_ROLE = keccak256("ALLOCATOR_ROLE");

    // The pinned ALMProxy and RateLimits contracts use the same CONTROLLER role ID.
    // https://github.com/sky-ecosystem/diamond-pau/blob/b0b7efd0d56f83b4543381750283fb77c718d3e5/src/ALMProxy.sol#L20
    // https://github.com/sky-ecosystem/diamond-pau/blob/b0b7efd0d56f83b4543381750283fb77c718d3e5/src/RateLimits.sol#L16
    bytes32 internal constant CONTROLLER_ROLE = keccak256("CONTROLLER");

    function isExecutable() external view override returns (bool) {
        if (!_pilotReady() || !_pauRolesReady() || !_agentReady()) return false;

        NFATFacility facility = NFATFacility(NFAT_FACILITY);
        return facility.recipient() == address(0) && address(facility.identityNetwork()) == address(0)
            && bytes(facility.baseURI()).length == 0;
    }

    function execute() external override {
        if (!_pilotReady()) revert PilotNotReady();

        // 1. Initialize the Diamond PAU.
        PAUInstance memory pau = PAUInstance({
            accessControls: TEST_HALO_ACCESS_CONTROLS,
            almProxy: TEST_HALO_ALM_PROXY,
            beacon: PAU_BEACON,
            controller: TEST_HALO_CONTROLLER,
            rateLimits: TEST_HALO_RATE_LIMITS
        });
        bytes32[] memory integrationIds = new bytes32[](1);
        integrationIds[0] = BeaconConfig.NFAT_HALO_INTEGRATION;

        // Call PAUInit.init with the Test Halo PAU instance and the NFAT_HALO_FACET integration.
        //   inst.accessControls = 0x241c83227a30D5C28Ab8641F99B2708ffb8B11e7
        //   inst.almProxy = 0xBEE5C2E8436e9834e6890A528E5B294D93b2Eec7
        //   inst.beacon = 0x829dC2b7E94B1954F0764E573f2E0d45Afa28199
        //   inst.controller = 0x37F628D95ceC5aDA038A1cca734573dbcb79d1cB
        //   inst.rateLimits = 0x372d6D3f411039B2341203EAB3CCC89D799aC0AE
        //   integrationIds = [bytes32("NFAT_HALO_FACET")]
        PAUInit.init(pau, integrationIds);

        // 2. Initialize and authorize the Test Halo AdministeredAgent.
        address[] memory actors = new address[](1);
        actors[0] = SOTER_RELAYER;
        address[] memory revokers = new address[](1);
        revokers[0] = TEST_HALO_AGENT_REVOKER;

        // Call AdministeredAgentInit.init with the ALM Relayer Safe as actor and the ALM Freezer Safe as revoker.
        //   agent = 0x1BbfC98a7d11E007CFA4119f8014Df42A4D55577
        //   p.admins = []
        //   p.actors = [0xfc6C70F76143565989385aB6B7F5acFa351c04e5]
        //   p.grantors = []
        //   p.revokers = [0xAc18FBCA42aC8cE3A22a5B057c88A877AAB38DFd]
        AdministeredAgentInit.init(
            TEST_HALO_AGENT,
            AdministeredAgentInitParams({
                admins: new address[](0), actors: actors, grantors: new address[](0), revokers: revokers
            })
        );

        // Call PAUInit.addAllocator to grant ALLOCATOR_ROLE on Test Halo AccessControls.
        //   inst = the PAUInstance from step 1
        //   agent = 0x1BbfC98a7d11E007CFA4119f8014Df42A4D55577
        PAUInit.addAllocator(pau, TEST_HALO_AGENT);

        // 3. Configure Test Halo issuance and repayment.
        // Previous values are from Ethereum block 26478359 (https://etherscan.io/block/26478359).
        INFATHaloController controller = INFATHaloController(TEST_HALO_CONTROLLER);
        IRateLimits rateLimits = IRateLimits(TEST_HALO_RATE_LIMITS);

        // Call nfatHalo_setMaxAnnualGrowthRate on the Test Halo Controller.
        //   facility = 0x02Cb9629B0806b11202C59433eCe4e664C521128 (Test NFAT Facility)
        //   maxAnnualGrowthRate = 0 -> 0.2e18 WAD (20%)
        controller.nfatHalo_setMaxAnnualGrowthRate(NFAT_FACILITY, MAX_ANNUAL_GROWTH_RATE);

        // Call setRateLimitData on Test Halo RateLimits for NFAT issuance to the Osero ALMProxy.
        //   key = 0x1b3adcdc77e43fd4c06a965d4563cdb2e9c758e7c3320092a9be7313f33a48c7
        //   maxAmount = 0 -> 5_000_000e18 (5,000,000 USDS)
        //   slope = 0 -> 1,000,000 USDS / 1 day
        //   Key getter nfatHalo_getIssueRateLimitKey(facility, to)
        //     facility = 0x02Cb9629B0806b11202C59433eCe4e664C521128
        //     to = 0x6d370e359e9cbd0Fd35Bb38fAF705D84238CB884
        rateLimits.setRateLimitData(
            controller.nfatHalo_getIssueRateLimitKey(NFAT_FACILITY, OSERO_ALM_PROXY), ISSUE_MAX, REFILL_RATE
        );

        // Call setRateLimitData on Test Halo RateLimits for USDS principal repayment.
        //   key = 0x52fd2c3f2939dbfc437a1bfc33c0ec043b8e0b62ddd3ca514f8d571a9b8d784e
        //   maxAmount = 0 -> 50_000_000e18 (50,000,000 USDS)
        //   slope = 0 -> 50,000,000 USDS / 1 day
        //   Key getter nfatHalo_getRepayPrincipalRateLimitKey(facility, gem)
        //     facility = 0x02Cb9629B0806b11202C59433eCe4e664C521128
        //     gem = 0xdC035D45d973E3EC169d2276DDab16f1e407384F
        rateLimits.setRateLimitData(
            controller.nfatHalo_getRepayPrincipalRateLimitKey(NFAT_FACILITY, USDS),
            REPAY_PRINCIPAL_MAX,
            REPAY_PRINCIPAL_REFILL_RATE
        );

        // Call setRateLimitData on Test Halo RateLimits for USDS interest repayment.
        //   key = 0x4e9d99704b5f09052f571cd68857ba0c4a95f8d7549e01d1615a741ca0b49ad0
        //   maxAmount = 0 -> 1_000_000e18 (1,000,000 USDS)
        //   slope = 0 -> 1,000,000 USDS / 1 day
        //   Key getter nfatHalo_getRepayInterestRateLimitKey(facility, gem)
        //     facility = 0x02Cb9629B0806b11202C59433eCe4e664C521128
        //     gem = 0xdC035D45d973E3EC169d2276DDab16f1e407384F
        rateLimits.setRateLimitData(
            controller.nfatHalo_getRepayInterestRateLimitKey(NFAT_FACILITY, USDS), REPAY_INTEREST_MAX, REFILL_RATE
        );

        // 4. Initialize the Test NFAT Facility.
        address[] memory freezers = new address[](1);
        freezers[0] = NFAT_FACILITY_FREEZER;

        // Call NFATInit.init with the Test NFAT Facility configuration.
        //   facility_ = 0x02Cb9629B0806b11202C59433eCe4e664C521128 (Test NFAT Facility)
        //   cfg.gem = 0xdC035D45d973E3EC169d2276DDab16f1e407384F
        //   cfg.name = "Pilot Test Allocation"
        //   cfg.symbol = "$PTA"
        //   cfg.almProxy = 0xBEE5C2E8436e9834e6890A528E5B294D93b2Eec7
        //   cfg.identityNetwork = address(0)
        //   cfg.baseURI = ""
        //   cfg.freezers = [0xAc18FBCA42aC8cE3A22a5B057c88A877AAB38DFd]
        NFATInit.init(
            NFAT_FACILITY,
            NFATConfig({
                gem: USDS,
                name: "Pilot Test Allocation",
                symbol: "$PTA",
                almProxy: TEST_HALO_ALM_PROXY,
                identityNetwork: address(0),
                baseURI: "",
                freezers: freezers
            })
        );

        // 5. Authorize the PAS Configurator.
        // Call PASAuthorizeInPAU.authorize to grant DEFAULT_ADMIN_ROLE on Test Halo AccessControls and RateLimits.
        //   configurator = 0xb7E61Df6CAb0A51E9A5dab1A7DD3f942dDe5b929
        //   accessControls = 0x241c83227a30D5C28Ab8641F99B2708ffb8B11e7
        //   rateLimits = 0x372d6D3f411039B2341203EAB3CCC89D799aC0AE
        PASAuthorizeInPAU.authorize(PAS_CONFIGURATOR, TEST_HALO_ACCESS_CONTROLS, TEST_HALO_RATE_LIMITS);
    }

    function _pilotReady() private view returns (bool) {
        if (block.chainid != 1) return false;

        IEnumerableIntegrations.Integration memory expected =
            BeaconConfig.buildNFATHaloIntegration(TEST_HALO_NFAT_FACET);
        IEnumerableIntegrations.Config memory registered = IBeacon(PAU_BEACON).getConfig(expected.id);
        if (keccak256(abi.encode(registered)) != keccak256(abi.encode(expected.config))) return false;

        return _pauReady() && _facilityReady();
    }

    function _pauReady() private view returns (bool) {
        if (IController(TEST_HALO_CONTROLLER).integrations().length != 0) return false;

        IAccessControls access = IAccessControls(TEST_HALO_ACCESS_CONTROLS);
        return access.getRoleAdmin(DEFAULT_ADMIN_ROLE) == DEFAULT_ADMIN_ROLE
            && access.getRoleAdmin(ALLOCATOR_ROLE) == DEFAULT_ADMIN_ROLE;
    }

    function _pauRolesReady() private view returns (bool) {
        IAccessControls access = IAccessControls(TEST_HALO_ACCESS_CONTROLS);
        IAccessControls proxy = IAccessControls(TEST_HALO_ALM_PROXY);
        IAccessControls limits = IAccessControls(TEST_HALO_RATE_LIMITS);
        return _hasSolePauAdmin(access) && _hasSolePauAdmin(proxy) && _hasSolePauAdmin(limits)
            && access.getRoleMemberCount(ALLOCATOR_ROLE) == 0 && proxy.getRoleMemberCount(CONTROLLER_ROLE) == 0
            && limits.getRoleMemberCount(CONTROLLER_ROLE) == 0;
    }

    function _hasSolePauAdmin(IAccessControls target) private view returns (bool) {
        return
            target.getRoleMemberCount(DEFAULT_ADMIN_ROLE) == 1 && target.hasRole(DEFAULT_ADMIN_ROLE, TEST_HALO_SUBPROXY);
    }

    function _agentReady() private view returns (bool) {
        IAdministeredAgent agent = IAdministeredAgent(TEST_HALO_AGENT);
        return agent.adminCount() == 1 && agent.getIsAdmin(TEST_HALO_SUBPROXY) && agent.actorCount() == 0
            && agent.grantorCount() == 0 && agent.revokerCount() == 0;
    }

    function _facilityReady() private view returns (bool) {
        NFATFacility facility = NFATFacility(NFAT_FACILITY);
        return
            facility.wards(TEST_HALO_SUBPROXY) == 1 && facility.wards(NFAT_FACILITY_DEPLOYER) == 0
                && !facility.stopped();
    }
}
