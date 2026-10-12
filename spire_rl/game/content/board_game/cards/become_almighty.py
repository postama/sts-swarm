"""Wish's Strength option. Source: cards/BGColorless/BGBecomeAlmighty.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGBecomeAlmighty+", 0, (
    Effect(EffectType.GAIN_STRENGTH, 2, Target.SELF),
), playable=False, card_kind=CardKind.STATUS)

CARD = CardDefinition("BGBecomeAlmighty", 0, (
    Effect(EffectType.GAIN_STRENGTH, 1, Target.SELF),
), playable=False, card_kind=CardKind.STATUS, upgrade=UPGRADED)
