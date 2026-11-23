# Player-recipient choices

`ChoosePlayer` suspends printed text for one living player, including the
chooser. Candidates are public actor IDs sorted for deterministic enumeration;
enemies and defeated players are excluded. The body binds `chosen_player` in
its own scope. Nested choices preserve their own binding and resume the
caller's remaining effects afterward. Owner references remain with the player
who played the card, even when another player receives the effect.

The shared pending-choice mechanism retains the physical parent, paid cost,
immutable history, remaining text and cleanup across worker serialization.
Model-facing mechanics expose a living-player scope and the ordinary typed
body, rather than selecting by a card name. Action exchange supports the
explicit `choose_player` action without changing development schema versions.

Power Through's imported English text says Block goes to any player; its Python
definition uses `Target.ANY_PLAYER`, while the one-player engine approximates it
as self. This is the direct source for the recipient choice. Native tests
exercise two-player actor states, self/other choices, defeated/enemy rejection,
Block cap, continuation ownership, nested scopes, immutable card cleanup,
preview equality and malformed worker snapshots. There is no claim of Python
multiplayer replay parity: Python has no corresponding multi-player state.

`CardPlay` and the state/rule API can resolve that recipient choice. The existing
`Combat` lifecycle still validates a single-player encounter. Its native test
checks the solo player-choice action and paid-card continuation; this mechanic
does not start a full multiplayer combat lifecycle or revise that boundary.
