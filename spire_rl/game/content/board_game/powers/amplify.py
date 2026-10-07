"""Amplify; source: powers/BGAmplifyPower.java and orbs/BGDark.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target
from ..orbs import DARK

POWER = PowerDefinition(
    "BGAmplifyPower",
    (Effect(EffectType.GAIN_ORB_TYPE_EVOKE_BONUS, 1, Target.SELF,
            orb=DARK),),
)
