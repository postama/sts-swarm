"""Meteor Strike and upgrade; source: cards/BGBlue/BGMeteorStrike.java.

The printed cost uses Powers in play. The pinned mod uses its combat Power
counter, which can differ after a Power leaves play.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition(
    "BGMeteorStrike+", 5, (Effect(EffectType.DEAL_DAMAGE, 15, Target.ENEMY),),
    strike=True, cost_reduction_per_power_in_play=1,
)
CARD = CardDefinition(
    "BGMeteorStrike", 5, (Effect(EffectType.DEAL_DAMAGE, 10, Target.ENEMY),),
    upgrade=UPGRADED, strike=True, cost_reduction_per_power_in_play=1,
)
