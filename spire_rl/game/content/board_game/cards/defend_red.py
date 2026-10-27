"""Source: cards/BGRed/BGDefend_Red.java."""

from ....definitions import CardDefinition, CardTag, Effect, EffectType, Target

UPGRADED = CardDefinition("BGDefend_R+", 1, (Effect(EffectType.GAIN_BLOCK, 2, Target.ANY_PLAYER),),
                          tags=(CardTag.STARTER_DEFEND,))
CARD = CardDefinition("BGDefend_R", 1, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),),
                      upgrade=UPGRADED, tags=(CardTag.STARTER_DEFEND,))
