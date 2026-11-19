# Second Wind

Module: `Spire.Content.BoardGame.Cards.SecondWind`. Uncommon Ironclad Skill,
cost 1. Exhaust every other non-Attack in hand, then gain 1 Block per exhausted
copy (2 upgraded). Attacks remain in hand and preserve their retained-copy
memory; leaving copies clear that memory. Second Wind finishes in discard.

The definition snapshots the hand count, applies a shared non-Attack bulk
transfer, subtracts the remaining hand count, converts the result to Block and
scales by the per-copy amount. Triggered draws resolve later, so they cannot
enter the Exhaust set or alter the reward. No Second Wind-specific engine
operation or mutable exhausted-hand counter is introduced.

Python `cards/second_wind.py` and the inspected `EXHAUST_NON_ATTACK_HAND` and
`GAIN_BLOCK_PER_HAND_EXHAUSTED` branches supply execution semantics. Pinned Java
`cards/BGRed/BGSecondWind.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` confirms cost, per-card Block,
upgrade, rarity and character. It delegates to external `BlockPerNonAttackAction`,
whose implementation is absent from the pinned checkout and has not been
independently inspected. Printed-card verification remains pending.

`scripts.port_second_wind_fixtures` captures 20 actual Python plays over both
variants, five hand compositions and starting Block 0/19. Compositions include
empty, all-Attack, single-Skill and mixed Attack/Skill/Power/Status/Curse hands.
Tests compare exact piles, retained memory, Energy, exhausted-copy counts and
Block, preserving raw Python Block beside the official cap-20 correction
(rulebook v2.30 p.24). State/definition exchange, exact previews and renaming
invariance are also checked.

A full-catalog Sentinel/Dark Embrace interaction verifies both variants: the
initial non-Attacks Exhaust, Block is awarded, and Second Wind enters discard
before the queued Energy and draws resolve. Newly drawn Skills remain in hand
and do not increase the Block reward. Rulebook p.12/p.18 supports this timing;
the interaction is not claimed as Python callback parity.

Synthetic Status/Curse definitions in these tests verify type membership, not
the separate return-to-supply lifecycle of printed board-game Status cards.
That lifecycle, Dexterity and other unported modifier interactions still require
their shared mechanic ports and final audit. Their absence is not a reduction
of the frozen Python completion scope.
