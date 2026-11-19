# Clothesline

Module: `Spire.Content.BoardGame.Cards.Clothesline`. Common Ironclad Attack,
cost 2. Hit for 3 damage (4 upgraded), then apply 1 Weak to the target. The
definition composes an ordinary hit group and a typed Weak effect, preserving
their order and the different attacker/defender resources.

Python `cards/clothesline.py` and inspected Java
`cards/BGRed/BGClothesline.java` pinned to
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, damage, Weak,
ordering and upgrade. Java confirms rarity/character. Independent printed
verification remains pending. Rulebook v2.30 p.24 supplies Weak behavior and
the three-token cap; p.14 supplies once-per-multi-hit consumption.

The basic-card harness captures 288 actual Python nonlethal plays across
variants, Strength 0/2, player Weak 0/1, target Vulnerable 0/1/3, target Block
0/3, existing target Weak 0/1/3 and two seeds. Tests compare exact resources,
status stacks, piles, RNG, previews, definition exchange and name invariance.

A real combat gives the enemy a two-hit action. Each 3-damage hit is reduced
to 2, then the single Weak token is consumed after the group. Separate tests
kill the target with and without another enemy alive; the target loses old
tokens and receives no later Weak. Raw Python's Weak gain after last-enemy
defeat remains in the fixture beside the official p.13 correction described
in [defeated-token behavior](../defeated_tokens.md). Corrected lethal behavior
is not claimed as raw parity. Additional unported status/Power interactions
remain in the final audit; these checks are not learning evidence.
