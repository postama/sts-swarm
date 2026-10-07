"""Static Discharge and upgrade; source: cards/BGBlue/BGStaticDischarge.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers import STATIC_DISCHARGE

UPGRADED = CardDefinition("BGStaticDischarge+", 2, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=STATIC_DISCHARGE),
), power=True)
CARD = CardDefinition("BGStaticDischarge", 2, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=STATIC_DISCHARGE),
), power=True, upgrade=UPGRADED)
