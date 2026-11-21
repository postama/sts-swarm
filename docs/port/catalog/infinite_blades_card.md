# Infinite Blades card

`Spire.Content.BoardGame.Cards.InfiniteBlades` registers `BGInfinite Blades`
and `BGInfinite Blades+`. Both cost one Energy and are uncommon Silent Powers.
The base applies one stack of the [Infinite Blades Power](infinite_blades_power.md);
the upgrade applies two. Their physical copies remain in the Power area.
Playing the card does not immediately gain Shivs: the installed ability acts
in later ordinary turn-start windows.

Python `cards/infinite_blades.py`, imported localization and pinned
`cards/BGGreen/BGInfiniteBlades.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on costs, stack grants,
metadata and upgrade behavior. Independent printed-card verification remains
pending. The shared turn sequence, token cap and overflow behavior retain the
official rule authority described in the Power and Shiv mechanic notes.

`scripts.port_basic_card_fixtures infinite_blades_card` records 16 actual Python
plays across both variants, initial Block, draw restriction and seeds. The
catalog harness compares resource and zone outcomes, RNG, exact play previews,
serialized definitions and mechanics invariance under renaming. Native tests
verify affordability, precise installed stacks, no immediate gain, retained
physical Power placement, and three later turn gains for each variant.

A combined native scenario plays both variants and Accuracy, then exercises
the resulting three-stack gain into two overflow attacks and a stored-token
use. These attacks use the shared Accuracy modifier without counting as cards.
Combat checkpoints and decision previews agree, while next-turn previews stop
at the unknown die-roll boundary instead of exposing the future roll.

This is reference behavior verification, not fresh printed-card verification,
complete Silent coverage, multiplayer component sharing, potion/copy/replay
support or evidence of learned transfer.
