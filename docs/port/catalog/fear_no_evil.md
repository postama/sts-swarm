# Fear No Evil

Module: `Spire.Content.BoardGame.Cards.FearNoEvil`. Uncommon Watcher Attack,
cost 1, hit for 2 (3 upgraded), then enter Calm only if in Wrath. Discard after
completion. The hit uses the old stance bonus; Calm entry grants no Energy
because it does not leave Calm. Neutral and Calm remain unchanged.

Python `cards/fear_no_evil.py`, imported English localization and inspected Java
`BGPurple/BGFearNoEvil.java` plus `actions/BGFearNoEvilAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on costs, damage, upgrade and
the Wrath-only Calm transition. Java checks Wrath when enqueueing its actions,
puts the hit before the selected stance change, and delegates to external
`ChangeStanceAction`, which was not inspected. Elixir checks after the hit,
as Python does; deferred reactions cannot change stance between those printed
operations. Independent printed-card verification remains pending. Shared
timing, immediate victory and stance rules follow rulebook v2.30 pp.12/13/17.

384 actual Python cases compare all stances, Strength/Weak/Vulnerable
combinations, enemy Block, Energy 0/1/2/6 and two seeds. Tests cover legal and
rejected plays, old-stance damage, the selected transition, resources, zones,
RNG, previews and state exchange. The shared hit/stance fixture refactor
preserves Eruption and Empty Fist output unchanged. Lethal fixtures retain
Python's raw post-victory Calm entry; Elixir follows immediate victory and
keeps Wrath when the last enemy dies. A second living enemy permits Calm entry.

A full Crescendo/Fear No Evil/Flying Sleeves turn verifies the initial Wrath
bonus, its absence on later hits, no immediate Energy refund, and no Wrath end
penalty after entering Calm. Deferred hit-triggered Wrath entry waits for the
printed condition, then grants a Calm exit refund only if the printed card
actually entered Calm. Definition serialization and renaming preserve
mechanics. No codec changes are needed. Copy/replay, passive modifiers and
end-of-combat cleanup remain outside coverage; no learned transfer is claimed.
