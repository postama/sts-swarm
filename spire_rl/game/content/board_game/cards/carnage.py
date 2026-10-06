"""Carnage and upgrade; source: cards/BGRed/BGCarnage.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGCarnage+", 2, (Effect(EffectType.DEAL_DAMAGE, 6, Target.ENEMY),), ethereal=True
)
CARD = CardDefinition(
    "BGCarnage", 2, (Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY),),
    ethereal=True, upgrade=UPGRADED,
)
