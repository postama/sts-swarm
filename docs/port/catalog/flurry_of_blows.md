# Flurry of Blows

Module: `Spire.Content.BoardGame.Cards.FlurryOfBlows`. Common Watcher Attack,
cost 0, hit for 1. If the owner changed stance this turn, hit twice total
(three times upgraded). All hits form one multi-hit group against the same
target, with shared modifiers and once-per-group Weak/Vulnerable consumption.
This is the board-game reference behavior, not video-game discard recovery.

Python `cards/flurry_of_blows.py`, imported English localization and inspected
pinned `BGPurple/BGFlurryOfBlows.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, damage, bonus hits,
upgrade and metadata. Java reads `stanceChangedThisTurn`, whose pinned update
patch was inspected with Indignation. Independent printed-card verification
remains pending. Shared timing, multi-hit and stance rules follow rulebook
v2.30 pp.12/14/17.

The definition uses the ordinary stance-change turn counter, a typed
conditional count (one versus two/three), and one hit group. It snapshots the
count on entry, so deferred hit-triggered stance changes cannot add hits to
the current card. Returning to the original stance still qualifies; merely
remaining in a stance does not. No new engine grammar is needed.

384 actual Python plays cover both variants, all current stances, changed/
unchanged history, Strength/Weak/Vulnerable, enemy Block, Energy 0/3 and two
seeds. The fixture pairs Python's history boolean with an Elixir counter;
separate full-transition tests establish the actual event/reset behavior.
Comparisons include legal actions, hit counts, resources, zones, RNG, previews
and state exchange. Definition round trips and renaming preserve mechanics.

A hit-triggered Wrath transition enables a second physical copy only after
the first card completes; repeated same-stance entries do not grow the counter.
A full Tranquility/Empty Fist sequence returns to Neutral with two changes,
enabling bonus hits. Warcry puts a later copy on top for the next turn, where
reset history restores one hit. Lethal cases verify no retargeting and ordinary
token consumption with or without another surviving enemy. Copy/replay,
multiplayer and end-of-combat cleanup remain outside this coverage; no learned
transfer is claimed.
