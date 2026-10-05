"""Source: cards/BGRed/BGDefend_Red.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition("BGDefend_R+", 1, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),))
CARD = CardDefinition("BGDefend_R", 1, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),),
                      upgrade=UPGRADED)
