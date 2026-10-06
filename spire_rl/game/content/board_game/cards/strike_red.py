"""Ironclad Strike; source: cards/BGRed/BGStrike_Red.java."""

from ....definitions import CardDefinition, CardTag, Effect, EffectType, Target

UPGRADED = CardDefinition("BGStrike_R+", 1, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),), strike=True, tags=(CardTag.STARTER_STRIKE,))
CARD = CardDefinition(
    "BGStrike_R", 1, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
    upgrade=UPGRADED, strike=True, tags=(CardTag.STARTER_STRIKE,),
)
