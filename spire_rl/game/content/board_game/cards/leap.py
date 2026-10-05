"""Base and upgraded Leap; source: cards/BGBlue/BGLeap.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGLeap+", 1, (Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),)
)
CARD = CardDefinition(
    "BGLeap", 1, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),),
    upgrade=UPGRADED,
)
