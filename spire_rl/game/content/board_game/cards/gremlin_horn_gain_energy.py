"""Gremlin Horn Energy option. Source: cards/BGColorless/BGGremlinHornGainEnergy.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


CARD = CardDefinition("BGGremlinHornGainEnergy", 0, (
    Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),
), playable=False, card_kind=CardKind.STATUS)
