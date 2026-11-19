# Conditional numerical expressions

`Quantity.conditional(condition, yes, no)` chooses between quantities with
the same unit. The predicate is the shared typed Condition structure, preserved
alongside both numeric branches in mechanics and worker exchange. This supports
state-dependent costs without a new card-specific cost field or name dispatch.

Ordinary resource reads remain live at evaluation. Event-amount and played-card
contexts bind recursively through the predicate and both branches, preserving
the existing snapshot rules. The same Energy expression supplies legal-action
affordability and authoritative payment; payment precedes printed text, so later
HP loss does not retroactively change an already-paid cost.

Tests cover live-resource effects, cost changes between plays, exact previews,
Retain-based payment before memory clearing, event-amount predicates, mixed-unit
rejection and card/rule/worker serialization. Values remain typed numerical
inputs, not number-name embeddings. These tests do not demonstrate learning.

This is a shared expression primitive. Individual catalog cost predicates still
require source evidence, and ongoing Power cost modifiers/X costs remain
separate ports.
