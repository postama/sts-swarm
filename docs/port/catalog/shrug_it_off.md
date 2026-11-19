# Shrug It Off and upgrade

Module: `Spire.Content.BoardGame.Cards.ShrugItOff`.
Common Ironclad Skill, cost 1. Base gains 2 Block; upgrade gains 3.
Both then draw 1 card. Effects are an ordered sequence of the same Block and
draw rules used by other entities.

Values, order and classification follow Python `cards/shrug_it_off.py` and
Java `cards/BGRed/BGShrugItOff.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`.
Independent printed base/upgrade verification remains pending.

`scripts.port_basic_card_fixtures shrug_it_off` records 16 actual Python plays
across both variants, starting Block 0/19, draw enabled/blocked and two RNG
seeds. Tests compare resources, ordered piles, RNG, preview consequences and
serialized mechanics. Raw Python Block remains beside corrected expectations
for the already established official cap of 20 (rulebook v2.30 p.24).
The prefix before an unknown draw exposes the Block gain without revealing the
drawn card. A focused test starts at the cap and verifies that drawing still
occurs while no false Block-gained ability is queued.

Wider passive modifiers, copy/replay mechanics and independent printed
verification remain separate work. Correct resource/preview behavior is not
evidence of learned transfer.
