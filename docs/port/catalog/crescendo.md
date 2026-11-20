# Crescendo

Module: `Spire.Content.BoardGame.Cards.Crescendo`. Common Watcher Skill,
cost 0 for both versions, Retain, enter Wrath, then draw 1 only when upgraded,
Exhaust. Re-entering Wrath ignores only the stance change; the upgraded draw
and Exhaust still occur. Ordinary shared rules execute the full definition.

Python `cards/crescendo.py`, imported English localization, and inspected Java
`BGPurple/BGCrescendo.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on these mechanics and metadata.
Java delegates stance entry to external `ChangeStanceAction`, which was not
inspected. Shared stance arithmetic follows official rulebook v2.30 p.17;
printed-text timing, delayed abilities and Retain memory follow pp.12/18.
Independent verification of the printed card and upgrade remains pending.

144 actual Python legal plays cover both variants, every starting stance,
Energy 0/1/6, fresh and Retained copies, draw allowed/blocked and two seeds.
Tests compare stance changes, Energy caps, card zones, retention memory, RNG,
legal actions, previews and state serialization. Elixir fixtures expose the
draw prefix explicitly for deterministic previews; Python comparison checks
the resulting draws, not a shared visibility implementation.

A hidden-draw preview test verifies that Wrath and the capped Calm exit refund
are already public when the upgrade requires chance, without exposing the draw
order or RNG. A combat interaction Retains two copies into the next turn,
applies Feel No Pain and Dark Embrace, verifies that upgraded printed draws
finish before Exhaust abilities, then checks ignored Wrath re-entry. Later
Flying Sleeves hits each receive the Wrath bonus; Exhaust-generated Block
absorbs the end-turn penalty. Definition round trips and renaming preserve
mechanics while base and upgrade remain distinct. No codec changes are needed.

Copy/replay, unported stance Powers, passive modifiers and end-of-combat
cleanup remain outside this coverage. Tests establish behavior and
representation consistency, not learned transfer.
