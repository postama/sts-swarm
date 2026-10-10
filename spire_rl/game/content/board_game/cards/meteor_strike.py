"""Meteor Strike and upgrade; source: cards/BGBlue/BGMeteorStrike.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition(
    "BGMeteorStrike+", 5, (Effect(EffectType.DEAL_DAMAGE, 15, Target.ENEMY),),
    strike=True, cost_reduction_per_power_played=1,
)
CARD = CardDefinition(
    "BGMeteorStrike", 5, (Effect(EffectType.DEAL_DAMAGE, 10, Target.ENEMY),),
    upgrade=UPGRADED, strike=True, cost_reduction_per_power_played=1,
)
