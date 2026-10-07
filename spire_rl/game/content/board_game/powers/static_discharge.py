"""Static Discharge; source: powers/BGStaticDischargePower.java and orbs/BGLightning.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target
from ..orbs import LIGHTNING

POWER = PowerDefinition(
    "BGStaticDischargePower",
    (Effect(EffectType.GAIN_ORB_TYPE_PASSIVE_BONUS, 1, Target.SELF,
            orb=LIGHTNING),),
)
