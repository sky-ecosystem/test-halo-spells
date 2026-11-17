# Test Halo Spells

Governance payloads for the Test Halo in the Sky ecosystem.

Keep each dated payload and its matching `.t.sol` tests together under `src/proposals/`. Extract shared test helpers into `src/test-harness/` as needed. Payload contracts implement `execute()` and inherit the default `isExecutable()` from `BaseSpell` or override it to express their own execution guard.

## Develop

Install [Foundry](https://getfoundry.sh/) v1.9.0 and initialize the pinned submodules after cloning.

```sh
git submodule update --init --recursive
forge fmt --check
forge build --sizes
forge test -vvv
```

Run only proposal tests with `forge test --match-path 'src/proposals/*'`.

## Upstream reference

The dated proposal layout, lifecycle ABI, compiler settings, submodule pins and CI checks follow [Osero Spells at `6c7a271`](https://github.com/osero-io/osero-spells/tree/6c7a271bc1c0fd037908a95b39b935d73ebd5f65). [`src/BaseSpell.sol`](https://github.com/osero-io/osero-spells/blob/6c7a271bc1c0fd037908a95b39b935d73ebd5f65/src/BaseSpell.sol) comes from that revision under the [MIT license](LICENSES/MIT.txt).
