# Catalyst

`Spire.Content.BoardGame.Cards.Catalyst` registers `BGCatalyst` and
`BGCatalyst+`. Both are uncommon Silent Skills costing one Energy and Exhausting
after use. Double the selected enemy's Poison, or triple it upgraded, subject
to the shared thirty-token pool.

The definition reads the target's live typed Poison resource and applies that
amount once more (twice more upgraded). It uses ordinary quantity scaling and
the same application rule as Deadly Poison. There is no Catalyst-specific
resolver operation or card-name dispatch. Existing Poison on other enemies
still consumes pool capacity; zero Poison stays zero. Only actual new tokens
produce debuff-applied facts.

Python `cards/catalyst.py`, imported localization and pinned
`cards/BGGreen/BGCatalyst.java`, `actions/BGDoublePoisonAction.java` and
`actions/BGTriplePoisonAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` support the values and composition.
Java's delegated actions add the current amount or twice that amount.
Independent printed-card verification remains pending. The global token cap
and later HP loss follow the separately documented official
[Poison rules](../poison.md).

`scripts.port_catalyst_fixtures` executes 128 actual Python scenarios through
the parameterized two-enemy Poison-card harness. Both variants, zero/one Energy,
target Poison 0/1/3/10/15/29/30, other-enemy pools, and seeds are covered where
the initial total is legal. Tests compare legal plays, token multiplication,
HP/Block, Energy, card/Attack counts, piles, Exhaust and RNG before and after
the later Poison callback. Exact previews and state/card exchange accompany
the comparisons; renaming preserves mechanics.

Native cases play Deadly Poison then both Catalyst variants, reaching one,
two and six tokens with live reads on successive plays. Other checks verify
zero-token behavior, shared-cap truncation, and an ability receiving the actual
five-token increase when the upgraded request is ten. These are correctness
checks, not learned transfer, fresh printed-card verification, complete
prevention/copy/replay support or multiplayer component-sharing coverage.
