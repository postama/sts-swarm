# Verified board-game definitions

Definitions here are verified against the pinned
[`StSBoardGameMod`](https://github.com/LuaViper/StSBoardGameMod) source commit
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. Each playable item is
kept in its own file and committed separately with a behavior test. Cards,
relics, enemies, and potions have separate registries. Upgraded card variants
are registered under their own keys ending in `+`.

The other imported localization records are reference assets, not playable
definitions. Many omit costs, HP, timing, targeting, and stateful behavior;
their Java implementations need individual conversion and tests. The
prototype examples in the parent `content` package are separate.
