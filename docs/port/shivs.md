# Shiv tokens

`Spire.Shivs` provides a numeric pool from zero to five for each player. New
states start at zero. Gains use typed count expressions, including resource
reads and quantities bound by surrounding effects. The public `shivs` resource
can also be read as a count in other composed rules. The pool survives turn
resets and is cleared when the combat scheduler reaches victory or defeat.

Each token-use action spends one stored token and runs the shared
[non-card Attack lifecycle](virtual_attacks.md): one base damage hit, ordinary
Strength/stance/Weak/Vulnerable behavior, one Attack fact, no card fact or
Energy/card-budget payment. During the Play phase the action selects a living
enemy. Pending choices and abilities take precedence over new token actions.
Card-only blocking Powers and exhausted Time Warp allowance do not prevent
these non-card actions. Empty pools, dead targets and uses outside Play are
not legal player actions.

A gain fills available storage and suspends immediately for each excess Shiv.
The player selects one living enemy to attack immediately, or an empty selection
to skip that gain. The stored pool remains at five in either case. Excess is a
pending gain decision, not extra stored tokens. The printed continuation and
physical card cleanup wait until all excess decisions finish. Target lists are
recomputed after each Attack; lethal completion abandons excess and remaining
printed text while preserving the Attack fact and physical card cleanup.

The gain representation includes a typed capacity and attack-or-skip policy.
Use rules expose typed token costs and the actual shared Attack tree. Public
observations contain counts and pending choices, while worker state includes
serializable continuations. Execution and previews share these transitions;
neither depends on a surrogate card ID or a special relic's identity.

## Evidence and intentional differences

The [official rulebook v2.30](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf),
printed pages 17–18, establishes five Shivs, initial zero, persistence until use
or combat end, separate non-card Attacks and immediate use or skipped gain when
tokens run out. The inspected file's SHA-256 is
`50bfb512dc1ac982a483ea1d2e61bb5ba856d96f73636b47e4372d0fe5d587a9`.
This supports solo token behavior; it does not establish shared component
availability across multiple players.

Secondary source: LuaViper's mod commit
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`, `BGGainShivAction.java`,
`BGTooManyShivsAction.java`, `BGShivsUseExtraShiv.java`,
`BGShivsDiscardExtraShiv.java`, `BGUseShivAction.java` and `BGShivs.java`.
The gain action inserts excess decisions ahead of remaining queued actions;
the choices use or discard an excess Shiv. Its global component limit and
Awakened One phase-change comments are unresolved source limitations.

Python's `GAIN_SHIV`, `UseShiv`, `DiscardExcessShiv` and `legal_actions` are
executed by `scripts.port_shiv_fixtures`. The 72 sequences vary starting pool,
gain, use/skip policy and seed, then use all stored tokens. Tests compare
available use/skip decisions, normalized stored/excess counts, hit outcomes,
status consumption, Energy, Attack/card counters, physical piles and RNG.
Worker round trips and exact action previews are checked throughout.

Python stores an unbounded aggregate count until excess is resolved. Elixir
keeps capped storage and a separate decision count; the comparisons normalize
that representation explicitly. A raw Python physical-card fixture also
demonstrates that printed Block gain and card cleanup happen before excess
decisions. Elixir instead pauses at the overflowing gain, following immediate
overflow resolution and the mod's action ordering. The existing correction
that suppresses generic card-play hooks for Shivs also applies.

Native tests cover printed continuation timing, Attack abilities, turn
persistence, zero Time Warp allowance and card-only gates, target changes after
kills, victory/defeat cleanup, owner scope, invalid pool/choice snapshots,
strict typed mechanic decoding and independent worker execution. These are
execution checks, not evidence of learned understanding.

## Remaining scope

[Scoped Shiv damage bonuses](shiv_bonuses.md) have separate primitive evidence.
[Per-use damage bonuses](shiv_use_bonuses.md) compose temporary quantities with
that same hit lifecycle without changing future uses.
The [Accuracy Power](catalog/accuracy_power.md) is registered separately.
[Blade Dance](catalog/blade_dance.md) has named gain and overflow evidence.
[Cloak and Dagger](catalog/cloak_and_dagger.md) verifies overflow before later
printed Block, including lethal interruption.
[Storm of Steel](catalog/storm_of_steel.md) derives gains from an optional
discard selection and preserves deferred discard abilities across overflow.
[Infinite Blades Power](catalog/infinite_blades_power.md) gains tokens through
the ordinary turn-start trigger and supports excess decisions at that boundary.
[Slice](catalog/slice.md) reads the live pool for conditional card damage
without spending a token or becoming a token Attack.
[Deflect](catalog/deflect.md) uses the same live resource comparison for a
separate conditional Block grant.
[Riddle with Holes](catalog/riddle_with_holes.md) covers four/five-token gains
and lethal overflow cleanup from a physical Skill.
[Unload](catalog/unload.md) captures the held pool and forces separate boosted
token uses with fresh enemy choices before parent-card completion.
The registered source surrogate templates and real-token history-copy hook
have [separate evidence and unresolved modifier/count qualifications](card_history.md). The token rules are not a claim of complete Silent or
multiplayer support. Shared physical token availability across players and
multi-phase enemy combat remain outside the current scheduler.
