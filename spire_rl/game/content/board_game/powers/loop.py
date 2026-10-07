"""Loop; source: powers/BGLoopPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target

POWER = PowerDefinition(
    "BGLoopPower",
    (Effect(EffectType.GAIN_ORB_LOOP, 1, Target.SELF),),
)
