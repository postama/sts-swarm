# Rushdown card

Module: `Spire.Content.BoardGame.Cards.Rushdown`. Uncommon Watcher Power,
cost 1 for both variants. Apply 2 Rushdown stacks (3 upgraded), then place
the physical copy in the Power area. There is no immediate draw; the shared
[Rushdown Power](rushdown_power.md) handles later eligible Wrath entries.

Python `cards/rushdown.py` and inspected pinned `BGPurple/BGRushdown.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, stacks, upgrade and
metadata. Independent printed-card verification remains pending. Shared
Power placement and delayed triggered-draw timing follow rulebook v2.30
pp.6/12/18. Multiple physical copies share a stacked ability, not independent
per-copy draw limits.

16 actual Python plays compare payment, resources, draw restrictions, zones
and RNG through the standard catalog fixture verifier. Focused checks verify
the exact two/three-stack applications at one Energy and no immediate reaction.
A full combat test plays both versions as separate physical Powers, enters
Wrath through Crescendo and draws five cards from their single shared trigger.
After ordinary end-turn discard and a new turn, Tranquility and another
Crescendo re-enable a five-card draw. Its unknown reshuffle preview stops for
chance. The physical Powers stay in their area across both turns.

Definitions, state and queued combat checkpoints round-trip through current
codecs; the standard verifier checks renaming invariance. No new simulator
grammar is needed. Concrete Tantrum ordering is verified in its
[own conversion](tantrum.md).
Copy/replay, passive modifiers and end-of-combat cleanup remain outside this
coverage; no learned transfer is claimed.
