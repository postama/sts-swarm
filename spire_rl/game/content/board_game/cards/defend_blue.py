"""Source: cards/BGBlue/BGDefend_Blue.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition("BGDefend_B", 1, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))
