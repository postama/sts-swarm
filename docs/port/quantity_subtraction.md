# Nonnegative quantity subtraction

`Quantity.subtract(left, right)` requires matching units and evaluates to
`max(0, left - right)`. The structural representation includes the two typed
operands and an explicit zero floor; it preserves numeric magnitudes rather
than introducing a token for each possible deficit. It can express a hand-size
draw deficit or missing HP using ordinary resource reads and existing effects.

Operands remain live until their consuming effect evaluates them. Draw already
evaluates its requested count once, so a target-hand-size expression does not
shrink the request while successive cards are drawn. Mixed known/unknown draw
previews resolve only the known prefix and expose a literal remaining count at
the chance boundary, without reading hidden identities or RNG.

The operator participates in actor, event, saved-value and selection-count
binding, including nested conditions through the existing quantity traversal.
It is independent of any card name. The codec requires the zero floor and
consistent units; older envelopes are rejected by the bumped versions.

Tests execute missing-HP healing, zero deficits, target-hand-size draws and a
partial known prefix, exercise scoped bindings, and reject malformed serialized
arithmetic. Card-specific authority and numeric thresholds belong in catalog
evidence. Correct execution and structural round trips do not establish learned
arithmetic or transfer.
