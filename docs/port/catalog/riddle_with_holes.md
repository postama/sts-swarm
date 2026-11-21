# Riddle with Holes

`Spire.Content.BoardGame.Cards.RiddleWithHoles` registers `BGRiddleWithHoles`
and `BGRiddleWithHoles+`. Both are uncommon Silent Skills costing two Energy.
The base gains four Shivs; the upgrade gains five. They use ordinary typed
[Shiv gain](../shivs.md), with immediate attack/skip decisions for excess,
then discard the physical Skill when its effects finish.

Python `cards/riddle_with_holes.py`, imported English localization and pinned
`cards/BGGreen/BGRiddleWithHoles.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on values, cost and metadata.
Java explicitly uses Skill type despite an attack-art path. The card's token
gain is not an Attack; individual token uses are separate non-card Attacks.
Independent printed-card verification remains pending. Shared token limits,
immediate excess resolution and modifier arithmetic retain the official
authority documented with the Shiv and hit primitives.

`scripts.port_riddle_with_holes_fixtures` runs actual Python plays through the
parameterized Shiv-gain card fixture harness also used by Blade Dance. Its 96
cases cover both variants, starting pools 0/3/4/5, use/skip/mixed overflow
policies, Accuracy 0/2 and two seeds. Tests compare normalized settled counts,
resources, hit outcomes, statuses, Energy, Attack/card counters, piles and RNG
after overflow and a subsequent stored-token use. Each decision checks exact
preview and serialized action/combat round trips. Intermediate checkpoints
verify capped storage and suspended cleanup instead of claiming raw Python
aggregate-pool or cleanup-timing parity.

Native checks verify two-Energy affordability, four/five numeric grants,
unchanged enemy HP and zero Attack count when storing tokens, and Skill/card
completion. A lethal first overflow Attack abandons further excess decisions,
clears the remaining pool through the combat scheduler and discards the Skill
exactly once. Definition renaming preserves mechanics. These checks do not
establish learned transfer, fresh printed-card verification, multiplayer token
sharing or potion/copy/replay coverage.
