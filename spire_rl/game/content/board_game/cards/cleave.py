"""Cleave and upgrade; source: cards/BGRed/BGCleave.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGCleave+", 1, (Effect(EffectType.DEAL_DAMAGE, 3, Target.ALL_ENEMIES),)
)
CARD = CardDefinition(
    "BGCleave", 1, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_ENEMIES),),
    upgrade=UPGRADED,
)
