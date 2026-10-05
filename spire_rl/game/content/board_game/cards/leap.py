"""Base Leap; source: cards/BGBlue/BGLeap.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition("BGLeap", 1, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),))
