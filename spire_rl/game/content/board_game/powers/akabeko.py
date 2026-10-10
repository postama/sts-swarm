"""Akabeko's Vigor power; source: powers/BGAkabekoPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target


POWER = PowerDefinition(
    "BGAkabeko",
    (Effect(EffectType.GAIN_NEXT_ATTACK_STRENGTH, 1, Target.SELF),),
)
