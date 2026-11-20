# Shared die availability guard

`Condition.die_rolled()` tests whether the publicly visible shared die has a
face. It accepts tentative and locked rolls, returns false before any roll,
and never samples RNG. Combine it first in an `all` condition before reading
`Quantity.shared(:die_face)`: short-circuiting avoids treating an unset die as
an invented numerical face. Observations still show an unset face as `nil`.

This supports Python's Spot Weakness `max_enemy_roll` guard, which rejects an
unset zero roll. Official play still occurs after the round die is locked
(rulebook v2.30 p.12); this predicate also supports standalone simulator calls.
It is a general state predicate rather than a Spot Weakness operation.

Tests cover unset, tentative and locked states, all six faces, unchanged RNG,
binding through generic conditions, rule and die-control serialization, malformed
arguments and preview/execution consistency. The mechanic representation keeps
the guard separate from the numeric face comparison. These are correctness
checks, not evidence of learned understanding.
