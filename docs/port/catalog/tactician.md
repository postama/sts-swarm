# Tactician and upgrade

Module: `Spire.Content.BoardGame.Cards.Tactician`.
Uncommon Silent Skill, unplayable. After manual discard, exhaust this physical
copy from discard, then gain 2 Energy (3 upgraded). Ordinary end-turn discard
and direct Exhaust do not activate the manual-discard ability.

Python `cards/tactician.py` and pinned Java `cards/BGGreen/BGTactician.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` establish the reference behavior.
Java queues the specific-card Exhaust ahead of Energy; Python's ordered body
does the same. Its unplayable sentinel is represented by explicit playability
and zero Energy cost, matching Python's definition. Independent printed
base/upgrade checks remain pending.

The shared intrinsic trigger binds the physical source copy. Its first effect
checks that the copy is still in discard before moving it to Exhaust. If another
ability has already moved it, the Exhaust is skipped and the queued Energy
still resolves. This follows Python's `EXHAUST_SELF_FROM_DISCARD` behavior;
the competing-card relocation interaction has not been independently verified
against an official printed clarification.

`scripts.port_tactician_fixtures` records eight actual Python manual-discard
outcomes across both variants and Energy 0/3/5/6. Tests compare Energy including
its cap, hand/discard/Exhaust piles, unplayability and cleared Retain memory.
Additional tests cover physical-copy isolation, stale location handling, excluded
end-turn/Exhaust events, exact previews and worker round trips.

A full catalog interaction plays Dark Embrace, uses Survivor to discard
Tactician, then checks self-Exhaust before Energy and the resulting Dark Embrace
draw. Tactician is excluded from that reshuffle while Survivor can be drawn after
its cleanup. No entity-name dispatch or special Tactician resolver was added.
Copy/replay behavior and printed-card verification remain separate work.
