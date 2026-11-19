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
