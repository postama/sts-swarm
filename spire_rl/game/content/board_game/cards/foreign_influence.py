"""Base and upgraded Foreign Influence; source: cards/BGPurple/BGForeignInfluence.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGForeignInfluence+", 2, (Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY),)
)
CARD = CardDefinition(
    "BGForeignInfluence", 2, (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),),
    upgrade=UPGRADED,
)
