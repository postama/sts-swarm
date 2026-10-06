"""Finisher and upgrade; source: cards/BGGreen/BGFinisher.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGFinisher+", 1,
    (Effect(EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED, 2, Target.ENEMY),),
)
CARD = CardDefinition(
    "BGFinisher", 1,
    (Effect(EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED, 1, Target.ENEMY),),
    upgrade=UPGRADED,
)
