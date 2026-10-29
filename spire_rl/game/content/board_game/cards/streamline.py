"""Streamline and upgrade; source: cards/BGBlue/BGStreamline.java.

The printed cost uses Powers in play. The pinned mod uses its combat Power
counter, which can differ after a Power leaves play.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition(
    "BGStreamline+", 2, (Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY),),
    cost_reduction_per_power_in_play=1,
)
CARD = CardDefinition(
    "BGStreamline", 2, (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),),
    upgrade=UPGRADED, cost_reduction_per_power_in_play=1,
)
