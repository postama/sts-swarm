"""Energy Up; source: powers/BGEnergyUpPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target

POWER = PowerDefinition(
    "BGEnergyUpPower",
    (Effect(EffectType.GAIN_ENERGY_PER_TURN, 1, Target.SELF),),
    max_stacks=999,
)
