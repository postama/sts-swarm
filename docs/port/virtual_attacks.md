# Non-card Attacks

`Spire.VirtualAttack` scopes an ordinary structured rule body as one Attack
without creating or moving a physical card. It reuses hit groups, Strength,
stances, Weak, Vulnerable, targeting and ordinary printed-effect sequencing.
Completion emits one `attack_played` fact and no `card_played` fact. It spends
neither Energy nor card-play allowance and does not consult card-only gates.
The eventual public token action remains responsible for phase and resource
eligibility; this interpreter rule is not itself a legal player action.

An explicit finish rule survives nested choices, serialized continuations and
lethal interruption. It finishes before the caller's remaining text. A repeated
virtual Attack consumes hit modifiers separately on each iteration; multiple
hits within one body retain ordinary grouped-hit behavior. A virtual body has
no physical source-card binding or inherited retained-card memory. An optional
immutable Attack definition is recorded as a nonphysical turn-history entry
before its body, independently of Attack/card event counters. It preserves
copy eligibility, typed cost and body without allocating a physical card or
requiring a catalog lookup. Owner bindings and caller quantities in the live
body do not rewrite the immutable historical definition. External
event quantities and actor targets still use the shared binding grammar.

The mechanics tree exposes the body, owner, typed one-Attack and zero-card
counts, and `spends_card_budget: false`. Observations and previews use the same
execution path. No additional hidden state or separate damage formula is used.

## Evidence and limits

The [official rulebook v2.30, printed page 17](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf)
states that each Shiv is a separate Attack, with separately applied Strength,
Vulnerable and Weak, and that Shivs do not count as cards. The inspected PDF has
SHA-256 `50bfb512dc1ac982a483ea1d2e61bb5ba856d96f73636b47e4372d0fe5d587a9`.

`scripts.port_virtual_attack_fixtures` executes Python's `_play_virtual_attack`
with actual base/upgraded Shiv surrogate definitions for 192 combinations of
damage, stance, Strength, Weak, Vulnerable, Block and RNG seed. Tests compare
HP, Block, status consumption, Attack/card counters, Energy, piles and RNG.
These cover arithmetic and counters, not full Shiv action parity.

A separate raw Python fixture demonstrates its generic card-play callback
firing for a Shiv surrogate. Elixir deliberately suppresses that callback,
following the official non-card distinction, while retaining Attack abilities.
Native tests cover deferred Attack abilities, card gates and zero Time Warp
allowance, nested Scry and worker round trips, lethal completion, modifier
grouping, retained-source isolation and strict lifecycle metadata decoding.

[Shiv token storage, overflow decisions and legal actions](shivs.md) build on
this shared lifecycle and have separate evidence. The 192 cases now also compare the source surrogate's immutable history
metadata. Native coverage checks history during a nested target choice, after
worker exchange, body-entry ordering, definition renaming and rejection of a
non-Attack history definition. Existing callers can omit history and keep their
non-recording behavior. No Codec development versions changed.

Shiv token history and its named surrogate registration now build on
this generic capability; see [history and its qualified modifier policy](card_history.md). The copied Shiv damage-modifier interpretation has
been raised with the user; Python records the already-boosted definition.
This primitive does not decide that catalog policy or establish learned transfer.
