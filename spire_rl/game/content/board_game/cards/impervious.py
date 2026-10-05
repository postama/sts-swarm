"""Base Impervious; source: cards/BGRed/BGImpervious.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition(
    "BGImpervious", 2, (Effect(EffectType.GAIN_BLOCK, 6, Target.SELF),), exhaust=True
)
