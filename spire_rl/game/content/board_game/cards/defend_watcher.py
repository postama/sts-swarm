"""Source: cards/BGPurple/BGDefend_W.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition("BGDefend_W+", 1, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),))
CARD = CardDefinition("BGDefend_W", 1, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),),
                      upgrade=UPGRADED)
