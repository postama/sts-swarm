# Storm of Steel

`Spire.Content.BoardGame.Cards.StormOfSteel` registers `BGStormOfSteel` and
`BGStormOfSteel+`. Both are rare Silent Skills costing one Energy. Choose any
subset of the other cards in hand, including none, and discard that subset.
Gain one Shiv per discarded card. The upgrade adds one Shiv independently of
the selection, including an empty selection or empty remaining hand.

The definition composes the shared simultaneous public-hand discard choice,
descending Energy-cost ordering, selected-count quantity, numeric addition and
[Shiv gain](../shivs.md). The played physical copy is already outside the hand
and is excluded from the selection. Selected copies lose their retained memory;
unselected copies preserve it. A nonempty subset is one discard action, with
per-copy manual-discard facts. An empty subset produces neither kind of fact.

Python `cards/storm_of_steel.py`, imported English localization and pinned
`cards/BGGreen/BGStormOfSteel.java` plus `actions/BGStormOfSteelAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` support the values, optional selection,
bonus, metadata and batch semantics. Java explicitly sorts the selected cards,
calls manual-discard callbacks for each copy and After Image once for a
nonempty batch. Independent printed-card verification remains pending.
The shared official timing rule defers abilities until the card finishes;
the official Shiv cap and immediate overflow decisions apply to its gain.

`scripts.port_storm_of_steel_fixtures` executes all legal Python discard
subsets in 72 scenarios, producing 264 settled outcomes. Coverage includes
both variants, 0/1/3 selectable cards with mixed costs and retained memory,
starting pools 0/4/5, Accuracy 0/2 and two seeds. Tests compare legal subsets,
discard ordering, retained copies, manual-discard counts, token counts,
HP/Block/statuses, Energy, Attack/card counts, physical piles and RNG.
Each decision checks exact previews and serialized actions/combat. Python's
aggregate overflow count is normalized explicitly. Elixir keeps physical card
cleanup suspended through overflow instead of claiming parity at Python's
earlier cleanup boundary.

Native coverage checks one-Energy affordability, zero-selection upgrade bonus,
name-invariant definitions, and actual After Image plus Reflex interaction.
Both abilities queue during the discard and remain unavailable until excess
Shiv decisions and card cleanup finish. Reflex's later draws do not change
the snapshotted selected-count reward. These tests do not establish learned
transfer, complete Silent coverage, multiplayer component sharing or
potion/copy/replay behavior.
