# Scry and draw-pile knowledge

Authority: official reprint rulebook v2.30 p.24. Scry inspects up to X available
draw-pile cards, permits discarding any subset, and preserves the order of the
remainder. It neither reshuffles nor draws cards. An empty draw pile has no
effect, even with cards in discard. Python `_resolve(SCRY)` and
`ChooseScryDiscards` implement these transitions as the secondary reference.

`Spire.Scry` is a typed rule with an owner and count quantity. Its mechanics
explicitly preserve no reshuffle, arbitrary subset discard and unchanged
remainder order. The inspection extends the existing top-first public knowledge
prefix without forgetting previously known cards beyond the inspected window.
Cards stay in the draw pile until selected for discard. Removing those cards
uses the shared physical movement path and updates the knowledge prefix. Every
selection is canonical in revealed top-first order; players cannot reorder
the remainder or the selected discard batch through this action.

The rule suspends through the common `PendingChoice`, with zero-to-window-size
bounds, revealed candidates, printed continuation and physical-card completion.
`choose_scry_discards` actions use physical IDs, not hidden indexes. A zero or
empty inspection creates no decision or Scry event. Drawing restrictions do not
block inspection. The current card remains in playing until the decision and
its remaining printed effects finish.

Unknown inspection stops a preview before revealing cards, preserving earlier
deterministic effects. It does not sample or expose the actual hidden order or
RNG. A fully known window previews exactly. Once inspected, known identities
and their mechanics are observable, and subsequent known draws preview through
the same execution rules. Discarding the complete known prefix can make a
following draw uncertain again. Actual Scry itself consumes no RNG.

Scry emits one `scry` count fact for a nonempty inspection. Each selected copy
emits ordinary movement/discard facts plus `scry_discarded`, derived from the
shared movement reason. It emits no hand-discard or discard-action fact.
Selected moves finish before those facts queue in a shared reaction window.
Intrinsic Scry-discard abilities can bind their own physical copy using the
same typed trigger representation as other intrinsic abilities.

## Verification and remaining scope

`scripts.port_scry_fixtures` captures 48 actual Python checkpoints and all
legal subset outcomes across requested counts 0/1/2/5, pile sizes 0/1/3, draw
restriction on/off and two seeds. Tests compare inspected identities, every
legal choice, pile/hand order and exact RNG. Native tests cover full/partial
prior knowledge, hidden alternatives with identical previews, ordered follow-up
draws, renewed uncertainty, shared versus manual discard facts, intrinsic
copy bindings, choice priority over queued reactions, observed mechanics,
worker/combat/action exchange and strict snapshot/schema validation.

Printed continuations and generic facts use the existing deferred reaction
interpreter. Python's synchronous Scry hooks are not claimed to have identical
timing in arbitrary synthetic combinations. [Immediate discard rules](scry_inline.md)
now compose with the [free-play lifecycle](autoplay.md) before the printed
continuation; their catalog evidence is separate. This base prerequisite alone
does not establish named-card completeness. Arbitrary known deck
positions, multiplayer-private knowledge and hidden-information search remain
separate scope. Execution tests are not evidence of learned transfer.
