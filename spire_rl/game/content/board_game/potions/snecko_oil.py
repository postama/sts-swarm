"""Snecko Oil; source: potions/BGSneckoOil.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target
from ..cards.dazed import CARD as DAZED


POTION = PotionDefinition("BGSneckoOil", (
    Effect(EffectType.DRAW_CARDS, 5, Target.SELF),
    Effect(EffectType.ADD_TO_DRAW_TOP, 2, Target.SELF, card=DAZED),
))
