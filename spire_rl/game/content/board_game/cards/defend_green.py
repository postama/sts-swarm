"""Source: cards/BGGreen/BGDefend_Green.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition("BGDefend_G", 1, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))
