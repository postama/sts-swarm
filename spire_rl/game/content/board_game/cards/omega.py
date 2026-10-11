"""Omega and upgrade; source: cards/BGPurple/BGOmega.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.omega import POWER as OMEGA


UPGRADED = CardDefinition("BGOmega+", 3, (
    Effect(EffectType.APPLY_POWER, 6, Target.SELF, power=OMEGA),
), power=True)

CARD = CardDefinition("BGOmega", 3, (
    Effect(EffectType.APPLY_POWER, 5, Target.SELF, power=OMEGA),
), power=True, upgrade=UPGRADED)
