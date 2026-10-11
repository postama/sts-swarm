"""Devotion and upgrade; source: cards/BGPurple/BGDevotion.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.devotion import POWER as DEVOTION


UPGRADED = CardDefinition("BGDevotion+", 1, (
    Effect(EffectType.APPLY_TIMED_POWER, 4, Target.SELF, power=DEVOTION),
), power=True)

CARD = CardDefinition("BGDevotion", 1, (
    Effect(EffectType.APPLY_TIMED_POWER, 3, Target.SELF, power=DEVOTION),
), power=True, upgrade=UPGRADED)
