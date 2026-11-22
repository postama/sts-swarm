# Typed quantities scaled by runtime counts

`Quantity.multiply(value, count)` multiplies a typed value by a dimensionless
`:count` expression. Its output keeps the value's unit. Both numeric operands
remain explicit in mechanics and strict serialization, with no schema-number
change. Actor bindings, captured event amounts, saved values, play context and
filtered card counts traverse both operands.

This supports abilities whose amount scales with both their stacks and the
actual event count. A single damage effect for damage-per-token times tokens
is one damage event; repeating one damage effect per token would change reaction
counts and timing. The operator does not introduce hits, repetition, arbitrary
unit multiplication, or card-name dispatch. Tests distinguish one damage event
from repeated events through Block absorption and downstream HP-loss triggers.
Card-specific source evidence belongs in the catalog summary table. Correct
execution and structural preservation do not establish learned arithmetic.
