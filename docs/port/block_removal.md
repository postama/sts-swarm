# Block removal and clearing

Authority: official rulebook v2.30 pp.12, 13 and 24 describes Block resets at
different phase boundaries for players and enemies. The base removal operation
subtracts Block, flooring at zero. Clearing is removal of a resource-read amount
and needs no separate effect opcode. It preserves HP and reports actual loss.

Python references: `LOSE_BLOCK` and `CLEAR_BLOCK` in `game/engine.py`. Tests cover
both roles, zero/partial/excess removal, composed clearing, consequence agreement,
and serialized round-trips. This does not yet schedule phase resets or implement
Block retention exceptions. Do not clear player and enemy Block at the same
boundary when the phase engine is ported.
