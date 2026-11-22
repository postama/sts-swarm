# Automatic public-zone transfers

`Program.transfer_all(owner, from, to, reason, options)` snapshots the physical copies in
a public source zone and moves them as one simultaneous batch. Sources are hand,
discard and exhaust; destinations are discard and exhaust, distinct from the
source. Hidden draw piles and movement into Power zones are outside this
operation. Their visibility and lifecycle rules need separate support.

An optional `filter` uses the same `CardFilter` trait predicates as player
choices. The default matches every copy. Filtered transfers require a catalog
context and inspect immutable kinds/flags rather than names. The mechanics
tree and codec preserve the predicate. Before/after public zone counts can be
combined with a quantity snapshot to derive how many copies moved, without a
special per-card counter or redundant player choice.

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

Filtered behavior tests cover non-Attack Exhaust including Skills, Powers,
Statuses and Curses, retained Attacks remaining in hand, empty matches, another
public source zone, derived moved counts, exact previews, required catalog
context and strict serialized filter presence. Deliberately misleading names
verify that traits rather than text determine membership.

`order_by: :energy_desc` optionally applies the same cost-key order as selected
transfers, with a required catalog and stable ties. Python maps X to key eleven
before descending ordering. The shared helper is also used by `ChooseCards`,
correcting its previous X-last interpretation. This physical pile order is
Python reference behavior; independent official ordering evidence is pending.
The criterion is structural data in mechanics and strict serialization.
