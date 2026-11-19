# Ordinary-draw control

`DrawControl.new(owner, blocked)` changes the existing public
`Zones.draw_blocked` flag through a typed rule. Its mechanics preserve the
boolean and an explicit `next_turn_reset` expiry convention. The next player's
turn reset clears the restriction before opening draws and die processing;
this is earlier than the engine's `turn_start` triggered-ability window.

The rule does not move cards, shuffle, change known-top information or consume
RNG. Ordinary draw consults the same flag for manual card effects, triggered
abilities and previews. A blocked draw remains observable and deterministic
even with a hidden draw pile. Direct card movement is still movement and is
not silently reclassified as a draw.

The control can also clear the flag explicitly. It uses the same interpreter
and consequence path in execution and preview; strict worker exchange rejects
non-boolean flags, missing expiry semantics and unsupported timing conventions.

Tests cover block/clear, unchanged known prefix and RNG, exact previews, a
known direct transfer and strict exchange. Actual next-turn opening-draw reset
and printed-program/trigger timing are verified by the Battle Trance catalog
tests. Source-specific status interactions remain part of their own mechanic
ports and final audit. This representation is independent of entity names and
does not establish learned understanding.
