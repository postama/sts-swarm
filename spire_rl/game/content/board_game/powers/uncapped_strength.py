"""Curiosity's Strength; source: powers/BGUncappedStrengthPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target


POWER = PowerDefinition("BGUncappedStrengthPower", (
    Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY,
           ignore_strength_cap=True),
))
