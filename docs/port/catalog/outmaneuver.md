# Outmaneuver

Module: `Spire.Content.BoardGame.Cards.Outmaneuver`. Uncommon Silent Skill,
cost 0, Retain. When played after being Retained last turn, gain 2 Energy
(3 upgraded). A fresh card can be played but grants no Energy. The definition
uses the shared played-card memory snapshot, comparison and Energy effect.

Python `cards/outmaneuver.py` and inspected Java
`cards/BGGreen/BGOutmaneuver.java` pinned to
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on Retain, cost, condition,
values and upgrade. Java confirms rarity/character and notes uncertainty about
Play Twice. The Python module records the printed when-played interpretation
for each play, including copies, but independent printed-card verification and
Elixir copy/replay support remain required audit work.

`scripts.port_outmaneuver_fixtures` records 12 actual Python plays across both
variants, Retained/fresh copies and Energy 0/4/6. Tests compare resources, zones,
memory clearing, exact previews and state/definition exchange. The memory is
captured before the played card leaves the hand. Drawing that discarded copy
back and manually playing it again does not restore its old Retain bonus,
following rulebook v2.30 p.18's memory rule. This second manual play is not a
copy/replay mechanic test.

A real Elixir combat retains the card through one end-turn discard, draws the
next turn's hand, exchanges the combat state, and plays it for 2/3 Energy on top
of the new turn's 3. Both variants are covered, including the shared cap of 6
(p.24). Definition renaming preserves mechanics. These checks establish
execution and visibility, not learned conditional reasoning.
