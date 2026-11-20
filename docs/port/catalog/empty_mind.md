# Empty Mind

Module: `Spire.Content.BoardGame.Cards.EmptyMind`. Uncommon Watcher Skill,
cost 1, draw 2 cards (3 upgraded), then enter Neutral and discard. It reuses
ordinary draw, sequencing and stance rules. Failed or blocked draws do not
skip the subsequent stance transition. The playing copy is outside the
discard pile during the printed draw and cannot draw itself.

Python `cards/empty_mind.py`, imported English localization and inspected Java
`BGPurple/BGEmptyMind.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on order, cost, upgrade and
metadata. Java delegates to external `ChangeStanceAction` and uses a visual
`NotStanceCheckAction`; those external implementations were not inspected.
Independent printed-card verification remains pending. Shared payment, card
zones, delayed abilities and stance arithmetic follow rulebook v2.30 pp.12/17.

144 actual Python cases cover both variants, every starting stance, Energy
0/1/6, draw allowed/blocked, empty/nonempty draw piles and two seeds. They
compare legal/rejected plays, Energy, stance-change counts, card zones, RNG,
previews and state exchange. Known top prefixes in the Elixir fixtures enable
deterministic previews; Python comparison checks resulting draws, not a shared
visibility implementation. Empty-pile cases verify that the played copy does
not enter the draw and stance exit still completes.

Unknown-draw previews stop after payment with the old stance and no exit
refund, exposing neither draw order nor RNG. Actual draws then finish before
Neutral entry and any capped Calm refund. A draw-triggered Calm transition
queues once per drawn copy and waits until all printed draws and Neutral exit
finish. Starting in Wrath grants no accidental Calm exit Energy from those
delayed reactions; repeated Calm entry is ignored. State and definition round
trips and renaming preserve mechanics. No codec changes are needed.

Copy/replay, passive modifiers and end-of-combat cleanup remain outside
coverage; no learned transfer is claimed.
