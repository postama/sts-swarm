# Physical card movement

`Spire.CardMove` moves one physical copy between ordered zones. The same
operation supports rule programs, played-card cleanup and end-turn discards.
It preserves copy identity, clears Retain memory on leaving hand, and appends
to the destination (the last draw-pile item is the top). Moving an already
placed playing copy again during cleanup would duplicate it; cleanup now checks
its actual location and leaves a copy moved by printed text where it is.

The representation includes owner, physical-card reference, source, destination
and reason. Typed source/chosen/drawn card bindings remain distinct from actor
bindings. Binding a chosen card does not implement choice enumeration: callers
must supply a legal choice. Public card-location predicates compose with other
conditions and can guard an ability whose card may have moved before resolution.
Neither names nor definition keys dispatch movement behavior.

Movement emits shared events: card moved, entering Exhaust, discard, and manual
discard. Cleanup discards emit no discard-ability event. End-turn discards emit
the general discard event but not the manual-discard event. These distinctions
keep ordinary cleanup from activating abilities intended for chosen discards.
Cleanup movement and card-play facts join one reaction window; effects printed
on the card still execute before queued reactions.

## Evidence and verification

Rulebook v2.30 p.12 establishes the being-played area, cleanup destinations and
end-turn discarding. Its p.18 FAQ establishes that cards forget prior hand
memory when leaving hand. The [official rulebook](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf)
is the rule authority. This establishes the shared lifecycle, not correctness
of any unported individual card.

`scripts.port_card_move_fixtures` records 15 Python cases using actual
`_resolve` and `_discard_chosen_hand` paths: hand to Exhaust, manual discard,
discard to hand/draw-top, and single-eligible Exhaust recovery. Tests compare
all participating ordered piles and Retain memory, conserve physical copies,
and check unchanged RNG. These synthetic cards have no intrinsic hooks.
Additional tests cover event distinctions, self-movement during play, typed
bindings, conditional movement, JSON exchange, and immutable simulations.

Exact consequences use the transition implementation. Previews of movement
from unknown draw positions stop before checking hidden membership.
Other movement previews expose only public piles and draw count, never hidden
draw order. [Known top prefixes](draw_knowledge.md) now support exact previews of
publicly placed cards; unknown draws retain the conservative boundary.

## Remaining scope

This is the shared transfer primitive. Intrinsic on-draw/on-exhaust/manual
discard hooks, multi-card choice enumeration, copy
generation, purge, temporary cost memory and card acquisition remain separate
ports. Base [intrinsic hooks](intrinsic_abilities.md) and
[Ethereal scheduling](ethereal.md) now have separate evidence.

## Thinking Ahead: choose after drawing

Imported `BoardGame:BGThinking Ahead` explicitly draws, then puts a card from
hand on top of the draw pile. Python's `cards.thinking_ahead` additionally uses
`requires_nonempty_hand_before_effects=True`, skipping that choice if the hand
was empty before the draw. The text has no such prerequisite. The port uses
the post-draw hand and the existing mandatory one-card choice, naturally doing
nothing only when that hand is empty. This corrects Python's guard, rather than
adding a condition to the card's structured rules. Fresh printed verification
remains pending; no Java source was consulted.

The parameterized Warcry/topdeck fixture harness preserves actual Thinking
Ahead's Python outcomes alongside the separately classified text-based cases.
It removes only the contradictory pre-draw guard for corrected expectations;
card values, RNG, draw restriction and pending topdeck behavior remain sourced
from the actual definitions. The existing printed-text-before-trigger rule also
requires topdeck selection and Exhaust cleanup before Dark Embrace can draw.
