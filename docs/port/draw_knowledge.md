# Known draw-top prefixes

Publicly moving a card onto the draw pile records its identity in a top-first
known prefix. Placing another card on top extends that prefix. Drawing or moving
a known copy out removes it from the record; reshuffling clears the record.
Worker decoding verifies that the prefix matches the actual draw pile.

Knowledge is observable state, separate from Retain/cost memory. Observers can
remember a placed card even though it forgot its hand memory. Official rulebook
v2.30 p.12 ordered effects and p.18 Tantrum/Rushdown FAQ establish
placement-before-draw behavior. Card values remain individually sourced.

Fully known draws preview exactly through execution's transition code. A mixed
draw resolves the known prefix and its real events, then stops before the unknown
remainder, with a typed remaining count. Hidden order/RNG are neither exposed nor
sampled. Reshuffles remain conservatively uncertain: this is explicit prefix
knowledge, not general belief-state inference.

Known top copies and their mechanics are visible in combat observations. Their
intrinsic definitions become visible; dormant unknown copies stay private.
State schema 12 preserves knowledge for trusted workers.

Tests compare hidden-order/RNG alternatives and cover exact/mixed draws,
overdraw, draw blocking, movement/reordering, reshuffles, visible mechanics and
strict serialization. Physical transitions reuse verified draw/movement rules.
These tests do not establish learned understanding.

[Scry](scry.md) extends and preserves this prefix through inspection and subset
discard. Arbitrary known positions, random insertion and hidden-information
search remain separate ports.
