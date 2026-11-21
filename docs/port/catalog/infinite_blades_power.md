# Infinite Blades Power

`Spire.Content.BoardGame.Powers.InfiniteBlades` registers `BGInfinite Blades`.
At the owner's ordinary turn-start window, gain one Shiv per stack if a living
enemy remains. Applications add stacks without a reference cap. The definition
composes an owner-scoped trigger, living-enemy condition, typed stack quantity
and shared [Shiv gain](../shivs.md); the interpreter does not inspect its name.

Python `powers/infinite_blades.py`, imported Infinite Blades localization and
pinned `powers/BGInfiniteBladesPower.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` support the amount, stacking and
living-enemy guard. Java uses `atStartOfTurn`. Elixir uses the existing ordinary
post-draw, post-die turn-start window, following official rulebook v2.30's
shared turn sequence. This is distinct from Foresight's explicit before-draw
exception. Fresh printed-card verification remains pending.

`scripts.port_infinite_blades_fixtures` executes 72 actual Python callbacks
across stacks 1/2/4, starting pools 0/4/5, Accuracy 0/2, use/skip overflow policies
and two seeds. Tests compare normalized stored/excess counts, HP, Block,
statuses, Energy, Attack/card counters and RNG after the callback and overflow.
Exact previews and worker round trips cover the decisions. These are callback
comparisons, not full Python turn-order parity; Python's aggregate overflow
storage is normalized explicitly.

Native scheduler coverage verifies that draw abilities read the old Shiv count
before this Power's gain, the die is locked before its ordinary start window,
and pending overflow decisions prevent ordinary card play. Three later turns
exercise persistent stacks and pool counts 2/4/5, with excess resolved on the
third gain. Other tests cover owner scope, additive applications, removal,
captured stack counts, capture/resolution living-enemy guards and mechanics
invariance under renaming. A queued ability keeps its captured quantity after
the Power is removed, subject to its living-enemy guard.

The [playable Infinite Blades card](infinite_blades_card.md) has separate
lifecycle evidence. This coverage does not establish printed-card verification,
multiplayer component sharing, potion/copy/replay behavior, complete combat
parity or learned transfer.
