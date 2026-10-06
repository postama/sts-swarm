"""Source: cards/BGPurple/BGStrike_W.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition("BGStrike_W+", 1, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),), strike=True)
CARD = CardDefinition("BGStrike_W", 1, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
                      upgrade=UPGRADED, strike=True)
