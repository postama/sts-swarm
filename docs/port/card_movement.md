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
from draw stop at an uncertainty boundary before checking hidden membership.
Other movement previews expose only public piles and draw count, never hidden
draw order. Explicit knowledge of cards placed on draw-top remains unported;
subsequent draws conservatively remain uncertain.

## Remaining scope

This is the shared transfer primitive. Intrinsic on-draw/on-exhaust/manual
discard hooks, Ethereal scheduling, multi-card choice enumeration, copy
generation, purge, temporary cost memory and card acquisition remain separate
ports. In particular, a movement reason named Ethereal does not implement the
end-turn rule or its exception for cards drawn by Exhaust abilities.
