# Rupture

Module: `Spire.Content.BoardGame.Cards.Rupture`. Uncommon Ironclad Skill,
cost 1 (0 upgraded). Gain 1 Strength, then lose 1 HP, then discard normally.
This is immediate printed text, not the video-game Rupture Power.

Python `cards/rupture.py` and imported English `BoardGame:BGRupture` text at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on Strength before HP loss.
The repository's `known_gameplay_gaps.json` records this as the printed order.
Inspected `BGRed/BGRupture.java` instead queues LoseHPAction before Strength;
it agrees on costs, quantities, kind and metadata. Elixir preserves Python's
recorded printed correction. This port has not independently inspected the
physical card; that evidence limit remains explicit. Official rulebook v2.30
p.12 requires top-to-bottom resolution, p.13 immediate defeat, and p.24 supplies
the Strength cap of 8 and HP-loss bypass of Block.

The definition composes ordinary capped Strength gain and direct HP loss.
80 actual Python plays compare both variants across starting Strength
0/1/4/7/8, Block, draw restrictions and two seeds. The shared harness checks
both participants' HP, resources, piles, RNG, previews, definition exchange
and mechanics invariance under renaming. Focused tests verify that Strength
already resolves before lethal HP loss through 20 Block. Other tests heal the
HP back and confirm that shared combat HP history still discounts Blood for
Blood and increases Masterful Stab's cost; the new Strength modifies Blood for
Blood's later hit. Unported modifiers remain outside coverage. These checks
are behavior evidence, not evidence of learned transfer.
