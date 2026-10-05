"""Base Protect; source: cards/BGPurple/BGProtect.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition(
    "BGProtect", 2, (Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),), retain=True
)
