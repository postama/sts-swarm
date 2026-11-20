# Empty Body

Module: `Spire.Content.BoardGame.Cards.EmptyBody`. Common Watcher Skill,
cost 1, gain 2 Block (3 upgraded), then enter Neutral and discard. The definition
composes the ordinary Block effect and stance transition without a new primitive.

Python `cards/empty_body.py`, imported English localization and inspected Java
`BGPurple/BGEmptyBody.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on this order, cost, upgrade and
metadata. Java delegates to external `ChangeStanceAction` and uses a visual
`NotStanceCheckAction`; those external implementations were not inspected.
Independent printed-card checks remain pending. Shared payment, printed-text
timing, stance arithmetic and Block limits follow rulebook v2.30 pp.12/17/24.

192 actual Python cases cover both variants, all stances, Block 0/18/19/20,
Energy 0/1/2/6 and two seeds. Tests compare legal and rejected plays, capped
Block, Energy, stance-change counts, zones, RNG, previews and state exchange.
Fixtures retain uncapped Python Block separately and classify official cap
corrections. The shared Block-before-stance fixture generator preserves
Vigilance's existing output unchanged.

A full Crescendo/Empty Body/Flying Sleeves turn verifies that leaving Wrath
removes the later hit bonus and end penalty, preserving the gained Block for
the enemy attack. A Block-triggered Calm transition waits until printed Neutral
entry and grants no duplicate Calm exit Energy. At full Block there is no
Block-gained reaction, while the printed stance exit still refunds Energy.
Definition serialization and renaming preserve mechanics. No codec changes
are needed. Copy/replay, passive modifiers and end-of-combat cleanup remain
outside coverage; no learned transfer is claimed.
