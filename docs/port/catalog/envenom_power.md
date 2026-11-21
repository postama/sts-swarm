# Envenom Power

`Spire.Content.BoardGame.Powers.Envenom` registers `BoardGame:BGEnvenomPower`.
Each owner-dealt Attack hit queues Poison equal to its captured stack count for
that hit's recipient. Blocked and zero-damage hits still qualify; HP loss is not
required. Ordinary damage/HP-loss effects outside hit groups do not qualify.
Each area-wave member and repeated hit supplies its own target. A target must
be alive when captured and again when the deferred ability resolves.

The definition composes `hit_dealt`, owner matching, a typed stack quantity,
event-bound target and live HP guards. It uses no mutable active-enemy pointer
or entity-key dispatch. Reapplication adds stacks for future captures; removal
does not delete queued snapshots. Shared Poison capacity remains authoritative.

Python `powers/envenom.py` explicitly defers `PLAYER_NORMAL_ATTACK` reactions
to action end with stack scaling and living-target guards. Pinned
`powers/BGEnvenomPower.java` at `6001b5c26cca103085d9cf36eb44b5f405c52cb9`
applies its amount to the target of a normal Attack without a positive-damage
test. Java leaves Shiv/Cunning Potion activation as a TODO; Python treats those
as normal Attacks. Elixir's shared hit path includes Shiv recipients. Fresh
printed-card verification remains pending, including these reference details.

The 64 `scripts.port_hit_target_trigger_fixtures` scenarios now run against the
named Power as well as the generic event-binding probe: two-hit single/area
cards, blocked/zero/lethal damage, stacks and seeds. Tests compare per-enemy HP,
Block and Poison, final discard and RNG after deferred reactions, with exact
reaction previews and serialized worker state. Native checks verify that two
queued recipients retain the old stack quantity through reapplication/removal,
and that renaming preserves mechanics. The shared event-binding suite separately
checks target death before resolution, Shiv hits and non-hit exclusions.

The [playable Envenom card](envenom_card.md) has separate lifecycle evidence. This does not establish
full multiplayer source attribution, unported Attack/copy lifecycles, incoming
Poison prevention or learned transfer.
