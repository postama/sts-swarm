"""Base and upgraded Bludgeon; source: cards/BGRed/BGBludgeon.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGBludgeon+", 3, (Effect(EffectType.DEAL_DAMAGE, 10, Target.ENEMY),)
)
CARD = CardDefinition(
    "BGBludgeon", 3, (Effect(EffectType.DEAL_DAMAGE, 7, Target.ENEMY),),
    upgrade=UPGRADED,
)
