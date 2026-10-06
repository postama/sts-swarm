"""Source: cards/BGBlue/BGStrike_Blue.java."""

from ....definitions import CardDefinition, CardTag, Effect, EffectType, Target

UPGRADED = CardDefinition("BGStrike_B+", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),), strike=True, tags=(CardTag.STARTER_STRIKE,))
CARD = CardDefinition("BGStrike_B", 1, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
                      upgrade=UPGRADED, strike=True, tags=(CardTag.STARTER_STRIKE,))
