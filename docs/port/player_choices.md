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

An explicit `auto_single` policy allows a sole eligible recipient to resolve
directly. It retains the same scoped binding and printed-text continuation;
with multiple recipients it still suspends for a public choice. The default
keeps explicit choices, preserving existing callers. Typed mechanics and worker
exchange preserve the policy on the existing development schema. Native coverage
compares direct execution/preview and a two-player suspended worker continuation.

Good Instincts, Protect and Ghostly Armor now use this recipient choice in both
variants. Their imported any-player text and Python `ANY_PLAYER` definitions
supply the target evidence. Forty-eight existing actual solo source scenarios
still match with automatic sole-player resolution. Native tests exercise all six
definitions with both recipients, caster-owned Block bonuses, payment/cleanup
ownership, worker continuations and separate Burst copy/original targets.
These remove those three card-level target approximations in `CardPlay`; the
full multiplayer Combat limitation remains separate.

Sentinel and Vigilance now also use selected Block recipients in both variants;
Swivel keeps its base self-only and selects another player only when upgraded.
Their recorded Python definitions and imported target text distinguish those
recipients from later caster-only effects. Existing solo source fixtures still
match (20 Sentinel, 144 Vigilance and 16 Swivel scenarios). Native tests check
Sentinel's Exhaust Energy remains with the physical caster, Vigilance changes
only the caster's stance after choosing Block, and Swivel's free Attack remains
with the caster. Shared Block triggers only the recipient's Juggernaut, whose
deferred target decision resolves after parent cleanup and belongs to that
recipient. This removes those card-level target approximations without changing
the single-player full-Combat boundary.
