# Stacked triggered Powers

`Spire.Power` defines a group of shared triggers. `PowerChange` applies or
removes a typed count of stacks through the same rule program used by cards and
other entities. Runtime instances live separately from immutable definitions
and physical Power-card placement. Repeated applications to one owner/group
combine stacks rather than installing duplicate trigger instances.
Optional [stack limits](power_caps.md) are explicit typed definition metadata;
additive applications saturate through the same shared Power-change path.
[Replacement applications](power_replacement.md) use explicit definition policy
while preserving those bounds and queued snapshots.
[Passive conditional hit bonuses](hit_bonuses.md) reuse typed conditions and
damage quantities independently of triggered abilities.
[Card-play restrictions and temporary expiry](card_play_blocks.md) are explicit
definition flags, resolved by the shared legality and end-turn lifecycle.

`Quantity.power(:stacks)` is a meaningful count expression. Binding the Power
instance snapshots this source count in its trigger body and predicates.
Event-time queuing preserves that body if stacks change or the Power is removed
before resolution. Ordinary state-resource reads remain live. Removing the last
stack unregisters future matches; already queued snapshots remain. Turn/combat
usage limits remain attached to the owner/group/ability slot across stack changes.
Applying a conflicting definition to an active group is rejected.

The typed shared `living_enemy_count` expression counts current living enemy
actors without naming a target. Conditions can use it both when an event occurs
and when the ability resolves. This supports source restrictions such as
`requires_living_enemy` without substituting a hard-coded enemy ID or leaking
future actions. On-death summoning remains separate scope.

Group keys identify which applications combine; they do not dispatch execution.
`Power.mechanics/1` excludes the key, while application rules carry its grouping
reference beside the structured definition. A future encoder must treat that
reference as identity/linkage, not a learned replacement for the rule structure.
Applied definitions and numeric stack counts are public state; hidden draw order
and RNG remain private. Full-state schema 9 also stores installed trigger rules.
Decoding rejects disagreement between those rules and the stated stack values.

## Evidence

The official rulebook v2.30 p.12 establishes Power-card placement and deferred
trigger resolution; p.13 establishes end-of-combat reset of Powers. Its p.18
Dark Embrace FAQ establishes an ongoing Exhaust-triggered draw interaction.
The [official rulebook](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf)
is authoritative. Individual Power values and stacking behavior still require
entity-specific source evidence.

Python `PowerDefinition`, `APPLY_POWER`, `power_stacks` and
`scale_with_power_stacks` supply the implemented reference scope.
`scripts.port_power_fixtures` captures 12 stack-scaled Exhaust-triggered Block
outcomes. Tests retain raw Python results and separately apply the existing
official player Block-cap correction where Python exceeds 20.
Additional tests cover combined applications, partial/full removal, frozen
queued bodies, typed stack predicates, stable limits, grouping independence,
conflicting definitions, preview/execution agreement and serialization.

## Remaining scope

This port supports deterministic triggered Powers and explicit application/removal.
It does not claim passive damage/cost modifiers, active-use Power actions,
other duration boundaries, special replacement rules, on-application
callbacks or end-of-combat cleanup. Immediate printed effects can be composed
before/after Power application, but catalog-specific ordering must be verified.
Enemy-source Powers requiring an opposing target or card-copy binding still
need their explicit selection/state plumbing. Catalog conversions remain separate.
