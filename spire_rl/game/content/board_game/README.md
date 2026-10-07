# Verified board-game definitions

Definitions here are verified against the pinned
[`StSBoardGameMod`](https://github.com/LuaViper/StSBoardGameMod) source commit
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. Each playable item is
kept in its own file and committed separately with a behavior test. Cards,
relics, enemies, potions, powers, and orbs have separate registries. Upgraded card variants
are registered under their own keys ending in `+`.

The other imported localization records are reference assets, not playable
definitions. Many omit costs, HP, timing, targeting, and stateful behavior;
their Java implementations need individual conversion and tests. The
prototype examples in the parent `content` package are separate.

`source_inventory.json` records every Java file under the pinned source's
card, relic, potion, monster, power, and orb directories. Run
`uv run python -m scripts.catalog_coverage` from the repository root to see which
source files have a cited module in the playable registry; add `--missing` to
list gaps. The
inventory includes support classes that need triage. A cited module is a
representation count, not proof that every interaction is implemented. Review
the source and behavior tests before calling an entity complete.

The orb inventory includes `DefaultOrb.java`, an unreferenced template in the
pinned mod. It is tracked as an unmapped source file rather than a playable orb.
