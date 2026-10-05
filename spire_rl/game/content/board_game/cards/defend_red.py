"""Source: cards/BGRed/BGDefend_Red.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition("BGDefend_R", 1, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))
