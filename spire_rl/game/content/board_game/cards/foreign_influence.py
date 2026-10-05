"""Base Foreign Influence; source: cards/BGPurple/BGForeignInfluence.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition(
    "BGForeignInfluence", 2, (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),)
)
