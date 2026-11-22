# Deferred triggers and event windows

Authority: official rulebook v2.30 p.12 requires all printed card text to finish
before abilities triggered by that card take effect. It also lets players choose
the order of simultaneous start/end-of-turn abilities; first-turn start abilities
include start-of-combat abilities in the same window. The p.18 Tantrum/Rushdown
FAQ confirms that printed placement finishes before triggered draws.

`Resolver` produces typed events from actual resource changes. Draw records each
shuffle and individual draw at its intermediate state so matching conditions
see the correct hand/pile counts. Reactions are queued, not run inside printed
text. `Reactions.record_window/2` groups simultaneous events; callers choose
among reactions in the earliest pending window. Distinct windows retain event
order, and reactions generated during resolution join later windows. This
ordering is explicit engine plumbing; card-specific replacement/priorities
still require review and are not inferred from sorted source identifiers.

Trigger definitions contain event/actor/optional physical-copy matching, event-time conditions,
resolution-time conditions, compositional bodies and turn/combat limits. Limits
reserve uses when queued; turn resets retain combat uses. Event-amount quantity
expressions snapshot actual gains/losses with their units, while ordinary
resource reads remain live until resolution. Unregistering stops future matches
without deleting previously queued snapshots. No probability is modeled yet.
The [event-target binding port](event_targets.md) captures the event actor and
dealt-hit recipient for bodies and predicates; nested future triggers keep their
own event scope.

An optional `actor_role` filter accepts `player` or `enemy`; nil accepts either.
It tests the role of the event actor and combines with actor identity and card
filters. For `debuff_applied`, that actor is the recipient, not the source of the
application. Rejected events do not reserve uses. The role is included in the
shared mechanics tree and strict worker exchange, rather than inferred from IDs.

`scripts.port_enemy_debuff_trigger_fixtures` exercises actual Python Distraction
callbacks in 12 scenarios with 60 resource checkpoints, including capped token
attempts and player debuffs. Elixir tests compare a generic enemy-filtered
trigger, applying the documented player Block cap correction. Separate tests
cover combined filters, captured Power quantities, reapplication, turn reset,
previews and serialization. This shared primitive does not register Distraction
as a playable Power or establish printed-card verification. Multiplayer credit
for which player applied a token remains unsupported.

An optional `card` filter matches the event's physical-copy ID. A missing
filter matches all cards; a specified filter excludes other copies and events
without a card. Nonmatches do not reserve turn/combat uses. Source-copy bindings
in filters, bodies and location conditions bind together before registration.
Unbound filters are rejected at registration. Definition names are never used
to identify the event's source copy.

This is the selection primitive needed for intrinsic card abilities. The pinned
Java reference attaches `BGSentinel.triggerOnExhaust` and
`BGReflex.triggerOnManualDiscard` to a card instance; Python invokes the
selected card's definition hooks in `_exhaust_card` and `_on_manual_discard`.
These are secondary implementation references, not printed-card verification.
No Sentinel or Reflex catalog conversion is claimed here.
Automatic [intrinsic-hook installation](intrinsic_abilities.md) has a separate port.
Focused tests exercise two physical copies, actor/event mismatches, missing
event card, matching-only limits, bound movement bodies, stale location guards,
unregistering queued snapshots, previews and strict serialization.

Python references: `_trigger`, `_flush_deferred_effects`, `_draw`, and
`TriggeredEffect` in definitions. `scripts.port_reaction_fixtures` generates
eight actual Python card plays for deferred, quantity-scaled enemy HP-loss relic
reactions, with/without turn limits. Tests compare final resources and cover
simultaneous-order choices, nested reactions, intermediate draw conditions,
limits, stale resolution conditions, source removal, serialization and previews
that stop at unknown draws.

State exchange added reactions in version 2. See [serialization](serialization.md)
for current state and definition versions. Earlier schemas are rejected rather
than silently dropping reactions or target structure.

Base card/action and phase integration have separate ports. Outstanding: definition-specific intrinsic
on-draw effects, replacement/coalescing, power stacks, die predicates, chance,
duration cleanup, target-choice continuations, fatal prevention and terminal
interruption. Queue tests do not claim full triggered-card or combat parity.

## Unresolved nested end-turn ordering: Clumsy, Feel No Pain and Decay

The curse batch exposes an unverified consequence of the existing scheduler.
Clumsy's Ethereal and Decay's end-turn damage enter the original end-turn
window. Exhausting Clumsy queues Feel No Pain in a later window; Decay must
therefore resolve before the new Block ability, even if Clumsy was chosen
first. Starting at ten HP and zero Block loses one HP with either original
ability order. Python likewise runs held-card effects before Ethereal cleanup,
so its eventual result agrees, but does not establish this selectable timing.

Official rulebook v2.30 pp.12 and 19 permits ordering end-turn abilities and
defines trigger timing, but the inspected text does not explicitly settle
whether a newly triggered Exhaust ability can interrupt remaining simultaneous
end-turn abilities. Imported Clumsy/Feel No Pain/Decay text supplies no ordering
exception (Clumsy localization itself is absent). No Java source was consulted.
This is an unresolved official-rule ambiguity, not a verified rule or a reason
to silently alter the global queue. A focused test pins the existing convention;
if immediate nested resolution is confirmed, change the shared scheduler and
its cross-entity tests separately. The affected catalog entries remain qualified.
