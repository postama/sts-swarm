# Reflex and upgrade

Module: `Spire.Content.BoardGame.Cards.Reflex`.
Uncommon Silent Skill, unplayable. Manually discarding the base draws 2 cards;
the upgrade draws 3. End-turn discard, Exhaust and played-card cleanup do not
activate this ability. The source-copy filter uses physical identity.

Python `cards/reflex.py` and pinned Java `cards/BGGreen/BGReflex.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` establish these values and timing.
Java's negative unplayable cost sentinel is represented as explicit
`playable: false` with a zero Energy quantity, matching Python's definition.
Independent printed base/upgrade checks remain pending.

`scripts.port_reflex_fixtures` records 12 manual-discard cases across both
variants, 0/1/4 draw cards and two RNG seeds, with a nonempty initial discard
pile. Tests compare ordered hands/draw/discard piles and exact RNG state
through multi-card reshuffles. Reflex can recycle into the hand while remaining
unplayable. Leaving hand clears Retain memory, and preview stops before the
unknown draw. Rules and pending abilities survive worker serialization.

A full Survivor interaction checks that Reflex is discarded by printed text,
Survivor then completes cleanup, and the deferred Reflex draw can see both cards
in the discard pile. The [Survivor order correction](survivor.md) remains
explicit; seed-coupled parity for that corrected order is not claimed.
The same test verifies that end-turn discard and Exhaust do not activate Reflex.
Copy/replay mechanics and printed-card verification remain separate work.
