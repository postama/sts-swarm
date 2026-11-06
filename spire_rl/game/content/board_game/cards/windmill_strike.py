"""Windmill Strike; source: cards/BGPurple/BGWindmillStrike.java.

The source leaves Play Twice's retained condition unresolved. The printed
"when played" bonus is applied to each play of the retained physical card.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGWindmillStrike+", 2, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY,
           bonus_if_retained_last_turn=5),
), retain=True, strike=True)

CARD = CardDefinition("BGWindmillStrike", 2, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY,
           bonus_if_retained_last_turn=3),
), retain=True, strike=True, upgrade=UPGRADED)
