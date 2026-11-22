# Block gain

Authority: official rulebook v2.30 p.24, Block entry (rendered page inspected).
Player Block is capped at 20. The player-board cap does not apply to enemies.
The engine now reports requested and actual Block gained through the same
operation that updates state. Resource expressions allow doubling existing
Block without introducing a separate doubling operation.

Intentional Python correction: `_gain_player_block` in `game/engine.py` adds
without the printed cap; Elixir clamps player Block at 20. Tests cover initial
Block from 0 through 20, zero/positive/large gains, enemy Block above 20,
composed doubling, state independence and consequence agreement. Python parity
is applicable only below the cap; do not overwrite the official expectation
with Python's out-of-range result.

This is the base operation. Dexterity and card-specific bonuses, Block-gain
triggers, token availability, reset/retention timing, and legal action integration
remain outstanding. No complete Block-mechanic or full-game parity is claimed.

## Juggernaut: gain reaching the cap

Python's `powers.juggernaut` tests `state.block < 20` after the gain. This
suppresses its ability when Block rises from 19 to 20 (or crosses 20, since
Python does not cap the resource). Imported `BoardGame:BGJuggernaut` instead
says that whenever you gain Block, deal damage; it includes no post-gain
less-than-20 restriction. Combined with the official p.24 Block cap, a gain
from 19 to 20 gains one Block and triggers once, while a gain at 20 gains
nothing and cannot trigger. This intentionally corrects Python, using the
shared actual `block_gained` event rather than a catalog-specific threshold.
A request for several Block is still one gain event, not one per point.
Distinct printed Block grants remain separate events; a later gain cannot
retroactively suppress an earlier positive-gain trigger. Fresh physical-card
verification remains pending. No Java source was consulted.

The parameterized triggered-Power fixture harness preserves Python's actual
Block and target results beside separately classified cap/actual-gain expected
results. Focused tests cover partial gains, zero requests, full storage,
separate grants, deferred targets, captured stacks, absorption, and hit-token
independence.
