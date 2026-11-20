# Inflame

Module: `Spire.Content.BoardGame.Cards.Inflame`. Uncommon Ironclad Power,
cost 2 (1 upgraded), immediately gain 1 Strength on play. The physical copy
moves to the Powers zone. This immediate grant reuses the ordinary Strength
resolver; it does not install an ongoing trigger or duplicate the Strength
resource in a synthetic Power stack.

Python `cards/inflame.py`, inspected pinned Java `cards/BGRed/BGInflame.java`
and imported English localization agree on the immediate grant. Java confirms
cost upgrade, kind, rarity and character. Reference commit:
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. The delegated external
`StrengthPower`/`ApplyPowerAction` implementation was not inspected; official
rulebook v2.30 p.24 supplies the ordinary maximum of 8 and per-hit bonus.
Independent printed-card verification remains pending.

The basic-card harness compares 80 actual Python plays across base/upgrade,
Strength 0/1/4/7/8, Block, draw restriction and two seeds. It verifies resources,
Power placement, other piles, RNG, preview/execution agreement, serialized
definitions and mechanics invariance under renaming. Extra tests play two
physical copies near the cap: both pay and move to Powers, while consequences
report only actual Strength gained. They also combine Flex, Inflame and Twin
Strike across four starting Strength values, round-trip the state, check both
hit consequences, and resolve the shared turn-end event. Only Flex's captured
temporary gain expires. This isolates resource duration rather than claiming
complete combat replay parity. End-of-combat Power cleanup and unported
modifiers remain outside this entry's verified coverage; no learning is tested.
