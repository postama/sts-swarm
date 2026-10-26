"""Orb Evoke; source: powers/BGOrbEvokePower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target

POWER = PowerDefinition(
    "BGOrbEvokePower",
    (Effect(EffectType.GAIN_ORB_EVOKE_BONUS, 1, Target.SELF),),
    max_stacks=999,
)
