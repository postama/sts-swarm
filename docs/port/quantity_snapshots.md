# Scoped quantity snapshots

`Program.snapshot(quantity, body)` evaluates a typed quantity once on entry.
`Quantity.saved(unit)` in its body refers to that value, retaining magnitude and
unit in both execution and the structural model input. Ordinary resource reads
remain live. This lets a program remember the hand size before discarding it
and draw that many cards later, without a card-specific combined operation.

The nearest enclosing snapshot supplies each saved value. A nested snapshot's
input may read its enclosing value, but its body uses its own value. There are
no named variables, assignment, mutation or arbitrary expressions. Missing
bindings and incompatible units fail explicitly. Explicit `Quantity.as/2`
retains existing unit-conversion semantics.

Snapshots bind before executing their body. If execution suspends for a choice,
the continuation already contains typed literal values, so serialization and
resumption do not recalculate them against the changed state. Event amounts,
card-play context and actor bindings retain their separate meanings. Preview
uses the same interpreter, and snapshots read only existing public resource
expressions; they do not reveal draw identities or future RNG.

Behavior tests cover saved versus live resource reads, nested scopes, use in
conditions, event amount binding, exact consequences, and a serialized discard
choice followed by the originally counted draw. Structural tests supplement
these checks but do not establish learned understanding. This is a shared
representation capability; card-specific source evidence belongs with each
catalog entry that uses it.
