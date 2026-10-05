"""Source: cards/BGGreen/BGDefend_Green.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition("BGDefend_G+", 1, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),))
CARD = CardDefinition("BGDefend_G", 1, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),),
                      upgrade=UPGRADED)
