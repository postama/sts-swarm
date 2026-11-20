# Inner Peace

Module: `Spire.Content.BoardGame.Cards.InnerPeace`. Uncommon Watcher Skill,
cost 1, draw 3 cards (4 upgraded) if already in Calm; otherwise enter Calm.
Discard after completing the selected branch. The definition uses one shared
stance condition with ordinary draw and stance-transition branches. Draw
restriction or an empty pile in Calm does not select the entry branch.

Python `cards/inner_peace.py`, imported English localization and inspected Java
`BGPurple/BGInnerPeace.java` plus `actions/BGInnerPeaceAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, draw counts, mutually
exclusive branches and metadata. The Java action delegates stance entry to
external `ChangeStanceAction`, which was not inspected. Independent printed-card
verification remains pending. Shared timing, delayed abilities and stance rules
follow rulebook v2.30 pp.12/17.

144 actual Python plays cover both variants, all stances, Energy 0/1/6,
draw allowed/blocked, empty/nonempty piles and two seeds. Tests compare legal
and rejected plays, branch traces, resources, stance changes, zones, RNG,
previews and serialization. The shared stance/draw fixture generator preserves
Empty Mind's output unchanged. Elixir fixtures explicitly expose known top
prefixes for deterministic previews; Python comparison checks results, not a
shared visibility implementation.

Hidden-draw tests verify that only Calm requires chance; Neutral and Wrath
enter Calm without inspecting or changing the hidden pile or RNG. A two-copy
sequence enters Calm with the first copy and draws with the second. Per-draw
Wrath reactions wait for the complete printed branch and cleanup, then the
first grants the ordinary Calm exit refund while repeated Wrath entries do
nothing. They cannot cause a fallback Calm branch to run. A later Empty Fist
uses Wrath's hit bonus and then exits it. Definition exchange and renaming
preserve the public stance condition and mechanics. No codec changes are needed.

Copy/replay, passive modifiers and end-of-combat cleanup remain outside this
coverage. No learned transfer is claimed.
