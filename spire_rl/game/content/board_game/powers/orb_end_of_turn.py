"""Orb End of Turn; source: powers/BGOrbEndOfTurnPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target

POWER = PowerDefinition(
    "BGOrbEndOfTurnPower",
    (Effect(EffectType.GAIN_ORB_PASSIVE_BONUS, 1, Target.SELF),),
)
