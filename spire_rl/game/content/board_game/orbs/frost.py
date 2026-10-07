"""Frost; source: orbs/BGFrost.java."""

from ....definitions import Effect, EffectType, OrbDefinition, Target

ORB = OrbDefinition(
    "BGFrost",
    passive_effects=(Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),),
    evoke_effects=(Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),),
)
