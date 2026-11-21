# Bane

`Spire.Content.BoardGame.Cards.Bane` registers `BGBane` and `BGBane+`. Both
are uncommon Silent Attacks costing one Energy. Deal one hit for two damage
(three upgraded), with two additional damage if the selected target currently
has any Poison. The bonus is fixed, not multiplied by token count, and does not
spend Poison. The card discards normally.

The definition composes a typed target Poison read, comparison, conditional
damage quantity and addition inside one ordinary hit group. It does not create
a second hit or consult other enemies' tokens. Shared Strength, stance,
Weak/Vulnerable and Block rules apply to that single resulting damage amount.

Python `cards/bane.py`, imported English localization and pinned
`cards/BGGreen/BGBane.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on the single-hit conditional
bonus, values, cost and metadata. Java calculates the bonus from the chosen
monster's positive Poison count. Independent printed-card checks remain pending.
The shared hit and Poison primitives retain their official rule authority.

`scripts.port_bane_fixtures` records 192 actual Python plays across both
variants, target Poison 0/1/30, Strength, Weak, Vulnerable, Block and seeds.
Tests compare resources, surviving Poison counts, card/Attack counters, piles
and RNG, with exactly one hit consequence, exact previews, worker round trips
and mechanics invariance under renaming. Native checks use actual Deadly Poison
between Bane plays, verify other-target isolation, one-Energy affordability,
lethal Poison cleanup and one-time card completion.

These correctness checks do not establish learned transfer, fresh printed-card
verification, full catalog coverage, complete reactive defenses or general
multiplayer/copy/replay behavior.
