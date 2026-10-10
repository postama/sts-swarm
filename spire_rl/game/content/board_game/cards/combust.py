"""Combust and upgrade; source: cards/BGRed/BGCombust.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.combust import POWER as COMBUST


UPGRADED = CardDefinition("BGCombust+", 1, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=COMBUST),
), power=True, card_kind=CardKind.POWER)

CARD = CardDefinition("BGCombust", 1, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=COMBUST),
), power=True, card_kind=CardKind.POWER, upgrade=UPGRADED)
