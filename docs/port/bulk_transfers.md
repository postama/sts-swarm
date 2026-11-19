# Automatic public-zone transfers

`Program.transfer_all(owner, from, to, reason)` snapshots the physical copies in
a public source zone and moves them as one simultaneous batch. Sources are hand,
discard and exhaust; destinations are discard and exhaust, distinct from the
source. Hidden draw piles and movement into Power zones are outside this
operation. Their visibility and lifecycle rules need separate support.

`CardMove.resolve_batch/2` is shared with simultaneous chosen-card transfers.
It moves every selected copy, clears hand retention memory, then records all
per-card facts in one window against the completed movement state. A nonempty
manual hand discard adds exactly one discard-action fact. Empty transfers add
none. End-turn discard and ordinary effect movement do not become manual actions.
Exhaust movement still supplies each physical copy's individual Exhaust fact.
Queued abilities resolve later through the ordinary reaction machinery.

There is no redundant choice when the definition requires moving every card.
The mechanics tree retains source, destination, reason and simultaneous timing.
Combining this operation with a quantity snapshot and ordinary draw can express
discard-the-hand-then-draw-that-many without an entity-specific resolver.

Behavior tests compare completed occurrence predicates, per-card and per-action
counts, retention cleanup, empty/end-turn cases, Exhaust facts, exact previews,
codec exchange and combat termination. Mixed rules, duplicate copies and hidden
sources are rejected. Source evidence for a card's use of this generic capability
is recorded with its catalog entry; broader replacement effects and arbitrary
simultaneous programs remain outside this operation.
