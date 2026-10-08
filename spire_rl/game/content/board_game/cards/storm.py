"""Storm and upgrade; source: cards/BGBlue/BGStorm.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers import STORM


UPGRADED = CardDefinition("BGStorm+", 1, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=STORM),
), power=True)
CARD = CardDefinition("BGStorm", 1, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=STORM),
), power=True, upgrade=UPGRADED)
