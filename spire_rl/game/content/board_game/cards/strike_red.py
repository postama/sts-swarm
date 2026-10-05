"""Ironclad Strike; source: cards/BGRed/BGStrike_Red.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition("BGStrike_R+", 1, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),))
CARD = CardDefinition(
    "BGStrike_R", 1, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
    upgrade=UPGRADED,
)
