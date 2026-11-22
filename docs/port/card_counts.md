# Filtered public card counts

`Quantity.card_count(owner, zone, filter)` counts physical copies matching a
shared `CardFilter` as a live typed quantity. Use it directly in quantities and
conditions; filtered evaluation takes catalog context. Wrap it in
`Program.snapshot/2` only when movement or a suspended continuation must retain
the earlier count as `Quantity.saved(:count)`. Nested snapshots shadow their own
body, enclosing continuations retain their own values, and pending choices store
captured values rather than recomputing them. No card key or display name selects
behavior. The former `snapshot_card_count/4` operation is retired.

Supported zones are hand, discard, exhaust, playing, Powers and Scry. The hidden draw
pile is rejected at construction and decoding. Filtered execution requires a
catalog, including for an empty zone; an unfiltered count needs no definitions.
Only copies in the chosen public zone are looked up. Preview and execution
share the counting path without consuming RNG or inspecting hidden copies.
This is a rule-building operation, not a new game effect or trigger event.

Flechettes, Impatience, Rage and Sands of Time now use the live quantity directly.
Their catalog provenance and printed-verification limits remain unchanged.
The quantity composes with comparisons, arithmetic, repetition and effects
without a card-specific resource or copied definitions in model observations.

Tests cover physical multiplicity, public zones, negated/empty filters, live
movement before capture versus movement after capture, scoped nesting across
serialized choices, event binding, codec round trips and hidden-pile independence.
The structured operation retains the filter, zone and numerical count binding;
tests do not establish learned understanding.
