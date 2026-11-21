# Base card-play lifecycle

Authority: rulebook v2.30 p.12 Pay/Choose/Being Played/Resolve/Cleanup, p.13
immediate player defeat and combat end, and p.18 Tantrum/Rushdown placement.
The base lifecycle checks affordability and living enemy targets, moves the
physical copy out of hand into `playing`, pays Energy, resolves the bound body
in order, cleans up to discard/Exhaust/powers/draw-top, and queues card-play
events. Queued abilities are resolved through explicit reaction choices.

Definitions have typed Energy costs, kind, compositional body, targeting,
playability and destination. `Card.mechanics/1` excludes the definition key;
renaming has no mechanical effect. Catalog keys identify definitions and
physical copies independently. Cards, catalogs and explicit play actions have
versioned JSON envelopes (see [serialization](serialization.md)); nested rules use typed actor references.
The catalog does not dispatch behavior by card name.

Cleanup and end-turn discard now share [physical card movement](card_movement.md).
Printed text can move its own physical copy; cleanup preserves that location
instead of duplicating the card.

`CardPlay` is a lifecycle service for the upcoming combat phase engine. It does
not by itself authorize playing outside the Play phase. Pending reactions block
another ordinary play. Deterministic action previews include costs and cleanup;
unknown draws stop while the played copy remains outside the piles. Exact
execution and previews use the same operation and transition code.

`scripts.port_card_play_fixtures` generates 42 cases through Python legal actions
and `step/PlayCard`: damage, draw/reshuffle, Exhaust, Power placement, draw-top
placement, unaffordable actions and terminal cases. Tests compare card-play
choices, HP/Block/Energy, all implemented card zones, RNG state and outcome.
This is parity of the supported base fields, not a complete GameState replay.
Additional tests verify live targets, distinct copies, cleanup-before-triggered
draws, conservative previews, serialization and renaming invariance.

## Intentional terminal-rule corrections

Eight of the 42 cases have separate corrected expectations; the raw Python
results remain in the fixtures. In a synthetic lethal-HP-loss-then-heal card,
Python continues and heals the dead player. Elixir stops after lethal loss. In
a last-enemy-kill-then-gain-Block card, Python continues and gains Block. Elixir
stops printed effects when combat ends. Rulebook p.13 makes both boundaries
immediate. These cases contain no fatal-prevention or on-death-summon abilities;
those exceptions must be integrated before evaluating the boundary in future.
Mechanical card placement still completes to preserve copy accounting; global
end-of-combat resets/rewards remain the phase/run engine's responsibility.

## Outstanding scope

No playable catalog conversion is claimed here. Base [hit modifiers](hits.md)
now have a separate compositional group. Powers' ongoing
abilities, advanced turn phases/Ethereal,
Cost modifiers, row/area selection, target-choice continuations,
copies, card acquisition, triggered fatal prevention and complete combat replay
are still pending. A Power card currently has base placement only; no ongoing
power may be considered ported without its separate structured rules. Base
[Retain and play snapshots](retain.md) have separate evidence.
Explicit [X-cost choices and captured play quantities](x_costs.md) now have
separate evidence, including free-play and pending-choice interactions.
Base [intrinsic abilities](intrinsic_abilities.md) now have a separate port.
Public-zone [chosen-card decisions](choices.md) can pause printed text and
preserve the playing copy until its continuation and cleanup finish.
