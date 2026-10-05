"""Source: cards/BGBlue/BGStrike_Blue.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition("BGStrike_B+", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),))
CARD = CardDefinition("BGStrike_B", 1, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
                      upgrade=UPGRADED)
