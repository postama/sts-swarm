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

Trigger definitions contain event/actor matching, event-time conditions,
resolution-time conditions, compositional bodies and turn/combat limits. Limits
reserve uses when queued; turn resets retain combat uses. Event-amount quantity
expressions snapshot actual gains/losses with their units, while ordinary
resource reads remain live until resolution. Unregistering stops future matches
without deleting previously queued snapshots. No probability is modeled yet.

Python references: `_trigger`, `_flush_deferred_effects`, `_draw`, and
`TriggeredEffect` in definitions. `scripts.port_reaction_fixtures` generates
eight actual Python card plays for deferred, quantity-scaled enemy HP-loss relic
reactions, with/without turn limits. Tests compare final resources and cover
simultaneous-order choices, nested reactions, intermediate draw conditions,
limits, stale resolution conditions, source removal, serialization and previews
that stop at unknown draws.

State exchange added reactions in version 2; it is now version 4 with typed
relative actor bindings and combat statuses. Rule/trigger envelopes are version 2. Earlier schemas
are rejected rather than silently dropping reactions or target structure.

Outstanding: card/action and phase integration, definition-specific intrinsic
on-draw effects, replacement/coalescing, power stacks, die predicates, chance,
duration cleanup, target-choice continuations, fatal prevention and terminal
interruption. Queue tests do not claim full triggered-card or combat parity.
