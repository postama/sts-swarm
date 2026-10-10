"""Frozen Core's Metallicize; source: powers/BGMetallicize2Power.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target


POWER = PowerDefinition(
    "BGMetallicize2Power",
    (Effect(EffectType.GAIN_METALLICIZE, 1, Target.SELF),),
)
