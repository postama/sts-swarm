# Definition-relative actor bindings

Definitions can use typed `self` and `target` references rather than fixed
simulator actor IDs. Binding walks the complete effect/quantity/condition/program
tree, including repeat counts, conditional branches and trigger predicates.
Concrete instance IDs remain distinct from relative bindings; the literal ID
"self" never acquires special meaning. Missing choices fail explicitly.

This supports reusable card, relic, power and enemy definitions without closures,
string substitution, entity-name dispatch or duplicated operations. Tests execute
one structured rule with different owners and amounts, verify trigger matching,
and round-trip unbound definitions. Card play supports living enemy selection.
[Enemy row state](enemy_rows.md) and row-plus-Boss membership are available;
[shared row/area effect execution](enemy_areas.md) is implemented. Conditional
target selection and dedicated row-choice actions are implemented through
[scoped enemy choices](enemy_choices.md).
Reactive bodies can also use [captured event actors and hit recipients](event_targets.md)
without depending on a mutable active-enemy selection.

Rule and trigger schema version 2 adds tagged actor-binding objects. State schema
includes those nested definitions; see [serialization](serialization.md) for its current version. Older schema versions are rejected
explicitly. References are represented structurally for model input, not as
learned entity-name embeddings. These tests establish mechanics preservation,
not learned transfer.
