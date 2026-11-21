# Bouncing Flask

`Spire.Content.BoardGame.Cards.BouncingFlask` registers `BGBouncingFlask` and
`BGBouncingFlask+`, uncommon Silent Skills costing two energy. The base places
one Poison twice; the upgrade places it three times. Each placement offers a
fresh living-enemy choice, allowing repeated or different recipients. A shared
repeat wraps a scoped enemy choice and ordinary typed Poison application.
There is no random targeting or new entity-specific engine primitive.

Python `cards/bouncing_flask.py`, imported English card text, pinned
`cards/BGGreen/BGBouncingFlask.java` and `actions/BGBouncingFlaskAction.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` support cost, placement counts and
separate choices. The Java action schedules the next selection and applies a
token to the current target. Fresh printed-card verification remains pending;
reference agreement is not official verification.

`scripts.port_bouncing_flask_fixtures` executes 48 Python scenarios covering
both versions, one/two living targets, insufficient/sufficient energy, seeds
and zero/29/30 initial Poison. It enumerates every legal successive choice path:
84 paths and 222 resource checkpoints. Tests compare HP, Poison, energy, RNG,
next candidate sets and final zones. Every pending choice round-trips through
worker state, previews match execution, and renaming preserves mechanics.

Elixir keeps the physical copy playing and its card/Skill counts unrecorded
until the final choice, then discards it and records one play. Python final
resources agree but its intermediate parent count/cleanup timing is not claimed
as parity. Native tests show Distraction remains unavailable throughout later
printed choices and triggers once after final cleanup. At the shared cap, later
placements add nothing but still complete the remaining choices and lifecycle.
This is sequential player allocation, distinct from simultaneous area's random
scarcity convention. Multiplayer source credit and other Poison limitations
remain those of the shared engine.
