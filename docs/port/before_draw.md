# Explicit before-draw abilities

Ordinary start-of-turn abilities keep their rulebook v2.30 p.12 timing after
normal draw, the shared roll and die controls. A new
`turn_start_before_draw` event represents text that explicitly overrides that
timing. It is independent of entity names and usable by Powers or other shared
triggers. It does not move existing `turn_start` abilities earlier.

After the turn reset clears Block, restores Energy, resets per-turn counters
and draw restrictions, and clears the previous shared die, Combat records the
before-draw event and enters its `draw` phase. The phase pauses for every queued
ability, nested choice and continuation. Only after that work settles does it
perform the normal draw and advance to `roll`. Known/unknown inspection and
draw previews use the existing chance boundaries; neither can expose the new
die before it is rolled.

The concrete source requirement is imported Foresight text, which explicitly
says to Scry before drawing. Python `powers/foresight.py` binds its Scry to
`TURN_START`, and `_start_turn` pauses before normal draw when that produces a
pending Scry. Pinned `powers/BGForesightPower.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` schedules Scry in its start callback
and explicitly notes that Foresight should finish before rolling. A fresh
printed-card inspection remains pending. The rulebook establishes ordinary
timing; it does not independently verify this individual card's exception.

Native tests verify reset values, untouched retained hand, no new die or RNG
use before inspection, choices blocking normal draw, preserved inspected order,
known draws preceding the roll chance boundary, ordinary start effects seeing
the full new hand, per-turn usage rearming, empty Scry followed by normal
reshuffle, exact deterministic previews and worker continuation through both
reaction and Scry checkpoints. Existing combat replays continue to verify
ordinary timing. There is no separate arithmetic or entity dispatch path.

Combat envelope version 5 adds the resumable `draw` phase. Nested state and
trigger schemas reject old timing grammars explicitly; see
[serialization](serialization.md). Foresight's [Power](catalog/foresight_power.md)
and [playable card](catalog/foresight_card.md) have separate conversion evidence.
Additional before-draw entities, triggered forced
plays and multiplayer are not completed by this prerequisite.
