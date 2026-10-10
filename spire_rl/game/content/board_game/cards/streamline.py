"""Streamline and upgrade; source: cards/BGBlue/BGStreamline.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition(
    "BGStreamline+", 2, (Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY),),
    cost_reduction_per_power_played=1,
)
CARD = CardDefinition(
    "BGStreamline", 2, (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),),
    upgrade=UPGRADED, cost_reduction_per_power_played=1,
)
