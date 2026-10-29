"""Buffer; source: cards/BGBlue/BGBuffer.java.

The printed text prevents the next HP loss. The pinned mod's BGBufferPower hook
only intercepts attack damage, so the simulator follows the printed rule for
direct HP loss as well.
"""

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
