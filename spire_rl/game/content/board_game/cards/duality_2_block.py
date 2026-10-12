"""Duality's fixed Block choice. Source: cards/BGColorless/BGDuality2Block.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


CARD = CardDefinition("BGDuality2Block", 0, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF, ignore_card_dexterity=True),
), playable=False, card_kind=CardKind.STATUS)
