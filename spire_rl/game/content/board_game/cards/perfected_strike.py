"""Perfected Strike and upgrade; source: cards/BGRed/BGPerfectedStrike.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGPerfected Strike+", 2,
    (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY, bonus_per_strike_in_hand=2),),
    strike=True,
)
CARD = CardDefinition(
    "BGPerfected Strike", 2,
    (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY, bonus_per_strike_in_hand=1),),
    upgrade=UPGRADED, strike=True,
)
