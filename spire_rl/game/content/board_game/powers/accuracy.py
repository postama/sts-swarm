"""Accuracy; source: powers/BGAccuracyPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target


POWER = PowerDefinition("BGAccuracy", (
    Effect(EffectType.GAIN_SHIV_DAMAGE_BONUS, 1, Target.SELF),
))
