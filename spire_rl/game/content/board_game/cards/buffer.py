"""Buffer; source: cards/BGBlue/BGBuffer.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.buffer import POWER


UPGRADED = CardDefinition(
    "BGBuffer+", 2,
    (Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER),),
    power=True,
)
CARD = CardDefinition(
    "BGBuffer", 2,
    (Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),),
    power=True, upgrade=UPGRADED,
)
