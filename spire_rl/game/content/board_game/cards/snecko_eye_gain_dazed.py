"""Snecko Eye Dazed option. Source: cards/BGColorless/BGSneckoEyeGainDazed.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from .dazed import CARD as DAZED


CARD = CardDefinition("BGSneckoEyeGainDazed", 0, (
    Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.SELF, card=DAZED),
), playable=False, card_kind=CardKind.STATUS)
