// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.34;

import {PAUInit, PAUInstance} from "diamond-pau/deploy/PAUInit.sol";
import {INFATHaloController} from "diamond-pau/src/facets/nfat-halo/INFATHaloController.sol";
import {IBeacon} from "diamond-pau/src/interfaces/IBeacon.sol";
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

import {SpellPayload} from "../SpellPayload.sol";

abstract contract TestHaloEthereum_20261203Config {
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
    address internal constant SOTER_RELAYER = 0xfc6C70F76143565989385aB6B7F5acFa351c04e5;
    address internal constant NFAT_FACILITY_FREEZER = 0xAc18FBCA42aC8cE3A22a5B057c88A877AAB38DFd;
    address internal constant TEST_HALO_AGENT_REVOKER = NFAT_FACILITY_FREEZER;

    function _pilotAddressesConfigured() internal pure returns (bool) {
        return TEST_HALO_CONTROLLER != address(0) && TEST_HALO_ACCESS_CONTROLS != address(0)
            && TEST_HALO_RATE_LIMITS != address(0) && TEST_HALO_ALM_PROXY != address(0) && TEST_HALO_AGENT != address(0)
            && TEST_HALO_NFAT_FACET != address(0) && NFAT_FACILITY != address(0) && SOTER_RELAYER != address(0)
            && TEST_HALO_AGENT_REVOKER != address(0) && NFAT_FACILITY_FREEZER != address(0);
    }
}

/// @notice Activates the Test Halo DPAU and its USDS NFAT Facility on Ethereum.
contract TestHaloEthereum_20261203 is SpellPayload, TestHaloEthereum_20261203Config {
    error InvalidExecutionContext();
    error PilotNotReady();

    uint256 internal constant MAX_ANNUAL_GROWTH_RATE = 0.2e18;
    uint256 internal constant ISSUE_MAX = 5_000_000e18;
    uint256 internal constant REPAY_PRINCIPAL_MAX = 5_000_000e18;
    uint256 internal constant REPAY_INTEREST_MAX = 1_000_000e18;
    uint256 internal constant REFILL_RATE = uint256(1_000_000e18) / 1 days;

    function isExecutable() external view override returns (bool) {
        return _pilotReady();
    }

    function execute() external override {
        if (address(this) != TEST_HALO_SUBPROXY) revert InvalidExecutionContext();
        if (!_pilotReady()) revert PilotNotReady();

        PAUInstance memory pau = PAUInstance({
            accessControls: TEST_HALO_ACCESS_CONTROLS,
            almProxy: TEST_HALO_ALM_PROXY,
            beacon: PAU_BEACON,
            controller: TEST_HALO_CONTROLLER,
            rateLimits: TEST_HALO_RATE_LIMITS
        });
        bytes32[] memory integrationIds = new bytes32[](1);
        integrationIds[0] = BeaconConfig.NFAT_HALO_INTEGRATION;
        PAUInit.init(pau, integrationIds);

        address[] memory actors = new address[](1);
        actors[0] = SOTER_RELAYER;
        address[] memory revokers = new address[](1);
        revokers[0] = TEST_HALO_AGENT_REVOKER;
        AdministeredAgentInit.init(
            TEST_HALO_AGENT,
            AdministeredAgentInitParams({
                admins: new address[](0), actors: actors, grantors: new address[](0), revokers: revokers
            })
        );
        PAUInit.addAllocator(pau, TEST_HALO_AGENT);

        INFATHaloController controller = INFATHaloController(TEST_HALO_CONTROLLER);
        IRateLimits rateLimits = IRateLimits(TEST_HALO_RATE_LIMITS);
        controller.nfatHalo_setMaxAnnualGrowthRate(NFAT_FACILITY, MAX_ANNUAL_GROWTH_RATE);
        rateLimits.setRateLimitData(
            controller.nfatHalo_getIssueRateLimitKey(NFAT_FACILITY, OSERO_ALM_PROXY), ISSUE_MAX, REFILL_RATE
        );
        rateLimits.setRateLimitData(
            controller.nfatHalo_getRepayPrincipalRateLimitKey(NFAT_FACILITY, USDS), REPAY_PRINCIPAL_MAX, REFILL_RATE
        );
        rateLimits.setRateLimitData(
            controller.nfatHalo_getRepayInterestRateLimitKey(NFAT_FACILITY, USDS), REPAY_INTEREST_MAX, REFILL_RATE
        );

        address[] memory freezers = new address[](1);
        freezers[0] = NFAT_FACILITY_FREEZER;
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

        // PAUInit requires the SubProxy to be the sole admin before PAS is authorized.
        PASAuthorizeInPAU.authorize(PAS_CONFIGURATOR, TEST_HALO_ACCESS_CONTROLS, TEST_HALO_RATE_LIMITS);
    }

    function _pilotReady() private view returns (bool) {
        if (block.chainid != 1 || !_pilotAddressesConfigured()) return false;
        if (
            TEST_HALO_CONTROLLER.code.length == 0 || TEST_HALO_ACCESS_CONTROLS.code.length == 0
                || TEST_HALO_RATE_LIMITS.code.length == 0 || TEST_HALO_ALM_PROXY.code.length == 0
                || TEST_HALO_AGENT.code.length == 0 || TEST_HALO_NFAT_FACET.code.length == 0
                || NFAT_FACILITY.code.length == 0 || PAU_BEACON.code.length == 0 || PAS_CONFIGURATOR.code.length == 0
                || OSERO_ALM_PROXY.code.length == 0 || USDS.code.length == 0
        ) return false;

        IEnumerableIntegrations.Integration memory expected =
            BeaconConfig.buildNFATHaloIntegration(TEST_HALO_NFAT_FACET);
        IEnumerableIntegrations.Config memory registered = IBeacon(PAU_BEACON).getConfig(expected.id);
        if (keccak256(abi.encode(registered)) != keccak256(abi.encode(expected.config))) return false;

        NFATFacility facility = NFATFacility(NFAT_FACILITY);
        return facility.wards(TEST_HALO_SUBPROXY) == 1 && facility.recipient() == address(0) && !facility.stopped();
    }
}
