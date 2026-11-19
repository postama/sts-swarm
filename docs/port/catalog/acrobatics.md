# Acrobatics

Module: `Spire.Content.BoardGame.Cards.Acrobatics`. Common Silent Skill,
cost 1: draw 3 cards (4 upgraded), then choose one card in the resulting hand
to discard. The played card remains outside the hand through the choice and
cannot be drawn from a reshuffle during its own printed draw.

Sources are Python `cards/acrobatics.py` and pinned Java
`cards/BGGreen/BGAcrobatics.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. They agree on cost, draw counts,
discard count and order; Java confirms character and rarity. Independent
printed-card verification remains pending.

`scripts.port_acrobatics_fixtures` reuses the Prepared reference harness with
the actual Acrobatics definitions. Its 72 scenarios cover both versions,
zero/one/two old hand cards, zero/one/three draw cards, blocked draws and two
RNG seeds, comparing every legal post-draw selection. A two-card initial discard
pile exercises reshuffles and exhausted draw supply. Tests compare resources,
RNG state, piles, retained-copy memory and manual-discard counts.

Raw Python discard order is retained beside the corrected expectation:
the chosen discard precedes cleanup of the played card, following rulebook
p.12 and the existing Survivor/Prepared correction. This is explicit corrected
parity rather than a claim of unchanged raw replay behavior.

Additional tests distinguish a fully known draw prefix, where exact draws and
the resulting choice are observable, from a partial prefix, where previews
consume only the known cards and stop before chance. Neither hidden identities
nor RNG are exposed as known consequences. Pending choices and card definitions
round-trip through the worker codec; renaming preserves mechanics. The tests
establish simulator behavior, not learned transfer.
