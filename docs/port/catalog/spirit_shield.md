# Spirit Shield

Module: `Spire.Content.BoardGame.Cards.SpiritShield`. Rare Watcher Skill,
cost 2 in both versions. Gain 1 Block separately for each physical card left
in hand. Base Exhausts; upgraded discards. All card kinds count, and the played
copy is outside hand before counting. The definition composes the shared hand
count, counted repetition and ordinary Block gain.

Python `cards/spirit_shield.py` and inspected Java `BGPurple/BGSpiritShield.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on costs, separate grants,
metadata and upgrade. Java queues one GainBlockAction per counted card.
Independent printed-card inspection remains pending. Rulebook v2.30 p.12
supplies played-card exclusion and printed-text-before-reactions timing;
p.24 supplies the player Block cap of 20. Python's gains exceed that cap.

48 actual Python plays span mixed hands of 0/1/4/12 other cards, Block
0/18/20, both variants and two seeds. Fixtures retain raw uncapped results.
Tests compare resources, piles, RNG, preview/execution equality, serialization
and mechanics under renaming. Separate gain consequences and a synthetic
Block-gain observer verify event multiplicity and cap suppression. Another
sequence plays Dark Embrace and Feel No Pain before Spirit Shield, then Body
Slam after reactions. Cleanup-triggered draws do not retroactively increase
the captured count; only base Exhaust adds the Powers' draw and Block reactions.
The large-hand case also preserves the absence of a hand-size limit.
Dexterity and unported passive modifiers remain outside coverage; future work
must retain per-grant modifier application. Tests do not show learned transfer.
