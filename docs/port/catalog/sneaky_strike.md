# Sneaky Strike and upgrade

Module: `Spire.Content.BoardGame.Cards.SneakyStrike`.
Common Silent Attack, cost 2. Base hits for 3; upgrade hits for 4. Afterwards,
if the owner manually discarded any card this turn, gain 2 Energy.
The refund does not reduce the up-front cost or make an unaffordable play legal.
Contains-Strike metadata is explicit.

Python `cards/sneaky_strike.py` and pinned Java
`cards/BGGreen/BGSneakyStrike.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` supply reference values, order and
classification. Independent printed base/upgrade verification remains pending.

The definition composes an ordinary hit, a condition over the typed manual-
discard counter and ordinary Energy gain. End-turn discards and cleanup do not
increment that counter. `scripts.port_sneaky_strike_fixtures` records 24
nonlethal Python scenarios across variants, 0/1/2 actual prior manual discards
and Energy 1/2/5/6, with Strength/Weak/Vulnerable/Block present. Tests compare
legality, damage, tokens, Energy, piles and counter values; exact previews,
card serialization and display-key invariance are checked.

A rule-based terminal test verifies that killing the last enemy prevents the
later refund, following rulebook v2.30 p.13 immediate combat end. That test is
distinct from the nonlethal Python parity comparisons.
Broader modifiers, copies/replays and printed verification remain separate work.
