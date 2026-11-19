# One-shot deferred abilities

`Deferred.new(trigger)` installs a structured ability for a later matching
event. The rule tree retains the complete trigger, actor/card filters,
conditions, body and explicit one-shot lifetime. Each application receives a
fresh monotonic instance ID; it is not grouped or dispatched by an entity name.

The ability is removed from future matching as soon as its first eligible
occurrence queues. Failed occurrence conditions leave it installed. Two
matching facts in one window cannot queue it twice. The queued body and
resolution condition remain independent snapshots, including after removal,
serialization or cancellation of future matching. Once queued, normal
reaction ordering, choices, previews and combat checks apply.

An installed future trigger owns its event-amount scope. An outer trigger's
amount does not silently replace it. To carry an earlier quantity into the
future, capture it explicitly in `Program.snapshot`; saved typed literals bind
when the deferred rule is installed. This lets a definition capture actual
capped resource gain and later remove precisely that amount, without maintaining
a card-specific temporary-resource field.

State records the live one-shot IDs and allocation counter. The codec requires
their presence and validates unique canonical IDs against the live trigger
registry. Public observations hide dormant copy-bound entries using the same
visibility rule as ordinary triggers. Complete worker state remains separate
from player observations.

Behavior tests cover actual capped-change expiration, repeated matching facts,
false occurrence predicates, nested event scopes, cancellation, exact previews,
serialized queued bodies, selectable simultaneous abilities and independent
worker clones. This primitive specifies first-matching-event lifetime; automatic
cross-combat cleanup and other duration conventions remain part of their own
ports and the full completion audit. Card-specific timing and source evidence
are documented separately. No training or learned-understanding claim is made.
