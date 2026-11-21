# Poisoned Stab

`Spire.Content.BoardGame.Cards.PoisonedStab` registers `BGPoisonedStab` and
`BGPoisonedStab+`. Both are common Silent Attacks costing one Energy. Deal one
ordinary hit, then apply one Poison (two upgraded) to the same enemy, and Exhaust
the physical copy. The definition uses an ordered hit group and typed Poison
application, preserving damage versus later Block-bypassing HP loss.

Python `cards/poisoned_stab.py`, imported English localization and pinned
`cards/BGGreen/BGPoisonedStab.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on values, ordering, cost,
upgrade and metadata. Independent printed-card checks remain pending. Shared
hit, terminal, token-cap and end-turn Poison behavior retain their documented
official rule authority.

`scripts.port_poisoned_stab_fixtures` records 192 actual Python plays and later
Poison callbacks across both variants, Strength, Weak, Vulnerable, Block,
initial Poison 0/29/30 and seeds. Tests compare HP, Block, statuses, Poison,
Energy, Attack/card counts, piles and RNG. Traces verify hit-before-application
ordering; exact previews and serialized state/definitions accompany the
comparisons. Definition renaming preserves mechanics.

Native cases verify one-Energy affordability and actual Dark Embrace drawing
after the Poison grant and Exhaust cleanup. A drawn-card ability reads the
already-applied Poison. Lethal initial hits clear existing Poison and skip the
later application on immediate victory; with another enemy alive, the later
application explicitly ignores the defeated target. In either case the card
finishes exactly once in Exhaust.

These checks do not establish fresh printed-card verification, learned
transfer, complete reactive defenses, multiplayer component sharing or general
potion/copy/replay support.
