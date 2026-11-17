// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.34;

import {Test} from "forge-std/Test.sol";
import {BaseSpell} from "./BaseSpell.sol";

contract SpellExample is BaseSpell {
    bool public ran;

    function execute() external override {
        ran = true;
    }
}

contract BaseSpellTest is Test {
    function test_DefaultExecutableAndExecuteEntryPoint() public {
        SpellExample example = new SpellExample();
        BaseSpell spell = BaseSpell(address(example));
        assertTrue(spell.isExecutable());
        spell.execute();
        assertTrue(example.ran());
    }
}
