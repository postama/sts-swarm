# Filtered public card counts

`Program.snapshot_card_count(owner, zone, filter, body)` counts physical copies
matching a shared `CardFilter` and binds that number to `Quantity.saved(:count)`
within its body. It uses the existing typed snapshot scope: nested snapshots
shadow their own body, enclosing continuations retain their own values, and a
pending choice stores the captured value rather than recomputing it later.
No card key or display name selects behavior.

Supported zones are hand, discard, exhaust, playing and Powers. The hidden draw
pile is rejected at construction and decoding. Filtered execution requires a
catalog, including for an empty zone; an unfiltered count needs no definitions.
Only copies in the chosen public zone are looked up. Preview and execution
share the counting path without consuming RNG or inspecting hidden copies.
This is a rule-building operation, not a new game effect or trigger event.

The immediate use is the Python Impatience condition (no Attacks left in hand),
referenced by pinned `BGColorless/BGImpatience.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. Its external ConditionalDrawAction
was not inspected; card-specific source limitations belong to its catalog note.
This operation also permits existing quantities, comparisons and effects to
use filtered counts without adding a card-specific resource or copying card
definitions into model observations.

Tests cover physical multiplicity, public zones, negated/empty filters, live
movement before capture versus movement after capture, scoped nesting across
serialized choices, event binding, codec round trips and hidden-pile independence.
The structured operation retains the filter, zone and numerical count binding;
tests do not establish learned understanding.
