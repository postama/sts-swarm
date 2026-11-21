# Captured event actors and hit recipients

`Target.event(:actor)` references the creature named by a triggering fact.
`Target.event(:target)` references the recipient of a `hit_dealt` fact. Hit
groups now attach the concrete recipient to each dealt-hit event, including
each member of an area wave and non-card Shiv Attacks. These references work
through ordinary effects, numerical resource reads and conditions. They are
distinct from a card's selected target, a Power owner and a pending enemy choice.

Installation preserves event references. When an eligible matching fact arrives,
`Trigger.capture` binds its actor identities and quantity before evaluating the
capture condition and queuing its body/resolution guard. Resource reads remain
live against those captured identities. A resolution guard can therefore skip
a target defeated by later printed hits without redirecting to another enemy.
Nested future triggers preserve their own event scope, just as they preserve
their own event-amount scope. Event references are not matching actor filters;
those remain concrete/source-relative identity filters.

All engine hit groups supply recipients. Synthetic `Event.new/5` calls can add a
recipient to a dealt-hit fact. Referencing a missing recipient fails explicitly,
and recording an unknown concrete recipient is rejected. Other event types do
not yet carry a separate target; their event actor remains available. This does
not add source-player credit to debuff events.

Mechanics encode tagged `event_binding` objects. Worker codecs accept only
`actor` and `target` and reject extra fields. Pending reactions contain concrete
captured targets, so worker replay needs no mutable active-enemy context. Atomic
effects and resource quantities now share `Target`'s accepted-reference guard,
including scoped chosen-enemy reads. Entity IDs identify instances, not mechanics.

`scripts.port_hit_target_trigger_fixtures` executes 64 actual Python Envenom
callbacks during generic two-hit cards: single/all-enemy scope, blocked/zero/
lethal damage, stacks and seeds. Elixir uses a generic triggered Power to compare
each target's HP, Block and Poison, final zones and RNG after deferred resolution.
Native tests cover live event-actor reads, captured-target death, independent
nested-trigger scope, owner filtering, Shiv recipients, non-hit resource effects,
previews and worker round trips. This is shared event-binding evidence, not an
Envenom catalog port or fresh printed-card verification. The pinned Java
`powers/BGEnvenomPower.java` at `6001b5c26cca103085d9cf36eb44b5f405c52cb9`
passes the attacked creature to a Poison application, but leaves Shiv/Cunning
Potion activation as a TODO. Correctness checks do not prove learned transfer.
