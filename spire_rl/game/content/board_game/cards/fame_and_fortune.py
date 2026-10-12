"""Wish's Miracle option. Source: cards/BGColorless/BGFameAndFortune.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGFameAndFortune+", 0, (
    Effect(EffectType.GAIN_MIRACLES, 5, Target.SELF),
), playable=False, card_kind=CardKind.STATUS)

CARD = CardDefinition("BGFameAndFortune", 0, (
    Effect(EffectType.GAIN_MIRACLES, 4, Target.SELF),
), playable=False, card_kind=CardKind.STATUS, upgrade=UPGRADED)
