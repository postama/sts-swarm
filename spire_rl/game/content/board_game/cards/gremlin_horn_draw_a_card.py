"""Gremlin Horn draw option. Source: cards/BGColorless/BGGremlinHornDrawACard.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


CARD = CardDefinition("BGGremlinHornDrawACard", 0, (
    Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
), playable=False, card_kind=CardKind.STATUS)
