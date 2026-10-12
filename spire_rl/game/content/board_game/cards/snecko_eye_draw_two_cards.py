"""Snecko Eye draw option. Source: cards/BGColorless/BGSneckoEyeDrawTwoCards.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


CARD = CardDefinition("BGSneckoEyeDrawTwoCards", 0, (
    Effect(EffectType.DRAW_CARDS, 2, Target.SELF),
), playable=False, card_kind=CardKind.STATUS)
