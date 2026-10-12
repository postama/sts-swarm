"""Wish's Block option. Source: cards/BGColorless/BGLiveForever.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGLiveForever+", 0, (
    Effect(EffectType.GAIN_BLOCK, 15, Target.SELF),
), playable=False, card_kind=CardKind.STATUS)

CARD = CardDefinition("BGLiveForever", 0, (
    Effect(EffectType.GAIN_BLOCK, 10, Target.SELF),
), playable=False, card_kind=CardKind.STATUS, upgrade=UPGRADED)
