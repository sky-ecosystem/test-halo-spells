# Test Halo Spells

Governance payloads for the Test Halo in the Sky ecosystem.

Keep each dated payload and its matching `.t.sol` tests together under `src/proposals/`. Include the target chain in each dated payload's name. Extract shared test helpers into `src/test-harness/` as needed. Payloads inherit the shared `SpellPayload` contract and implement `execute()`. They can override `isExecutable()` to add an execution guard.

## Develop

Install [Foundry](https://getfoundry.sh/) v1.9.0 and initialize the pinned submodules after cloning.

```sh
git submodule update --init --recursive
forge fmt --check
forge build --sizes
forge test -vvv
```

## December 3, 2026 NFAT pilot

The [payload](src/proposals/TestHaloEthereum_20261203.sol) uses the deployed mainnet addresses. The ALM Freezer Safe serves as both the agent revoker and the Facility freezer. The pilot leaves the optional identity network and base URI unset.

Core must authorize StarGuard and register the audited `NFAT_HALO_FACET` selector table on the PAU Beacon. The payload grants the PAS Configurator admin on Halo AccessControls and RateLimits. The separate Core setup must allow the PAS configuration in BeamState and pair the Halo cBEAM with its RateLimits contract. The ramp requires a 24-hour cooldown, a maximum change factor of `1.2e18` and bounded defaults. Osero configures its own Prime limits. [Core coordination](https://dewiz-workspace.slack.com/archives/C0CFQ2CAMAQ/p1794929786642249) · [Ramp-up plan](https://docs.google.com/document/d/1cM8WA1sL9a4LWR8HPq0Q8ZmBtKcqksAbc-azx7lNNHU)

```sh
forge test --no-match-contract TestHaloEthereum_20261203_ForkTest
# With ETH_RPC_URL set to an Ethereum archive RPC:
forge test --match-contract TestHaloEthereum_20261203_ForkTest -vvv
```

With the deployment constants unset, CI forks Ethereum at block `26451291` using `ETH_RPC_URL`, deploys a fresh payload on the fork, and logs its runtime code hash. After deployment, fill in `DEPLOYED_SPELL`, `DEPLOYED_SPELL_CODEHASH`, and `DEPLOYED_SPELL_BLOCK` in the test contract. The fixture forks at that block and checks the deployed payload's runtime code hash. The deployment block must still contain the pilot's pre-initialization state.

The base `setUp()` selects the fork and deploys or loads the payload using the constants passed to its constructor. It calls `setUpSub()` to register the Halo facet on the Beacon, then sets StarGuard's seven-day plot window, grants it a SubProxy ward, and plots the payload with its runtime code hash. The execution test calls `StarGuard.exec` as an unprivileged keeper and verifies the initialized state.

Before release, rehearse the final Core cast from its pre-cast state. Check that the cast plots the approved payload address and runtime hash with a seven-day deadline, then execute that plot. Verify the Safe owners, thresholds, modules, and guards. Reconcile the Facility's `Rely/Deny`, `Kiss/Diss`, and `AddFreezer/RemoveFreezer` history through the rehearsal base block to account for all existing wards, buds, and freezers.

The pilot payload and tests are licensed under the GNU AGPL v3 or later. [License](LICENSES/AGPL-3.0.txt)

## Upstream reference

The dated proposal layout, lifecycle ABI, compiler settings, submodule pins and CI checks follow [Osero Spells at `6c7a271`](https://github.com/osero-io/osero-spells/tree/6c7a271bc1c0fd037908a95b39b935d73ebd5f65). `src/SpellPayload.sol` adapts [Osero’s lifecycle contract](https://github.com/osero-io/osero-spells/blob/6c7a271bc1c0fd037908a95b39b935d73ebd5f65/src/BaseSpell.sol) under the [MIT license](LICENSES/MIT.txt).
