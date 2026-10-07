"""Loop and upgrade; source: cards/BGBlue/BGLoop.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers import LOOP

UPGRADED = CardDefinition("BGLoop+", 1, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=LOOP),
), power=True)
CARD = CardDefinition("BGLoop", 1, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=LOOP),
), power=True, upgrade=UPGRADED)
