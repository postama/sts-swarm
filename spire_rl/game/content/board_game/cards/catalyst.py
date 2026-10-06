"""Catalyst and upgrade; source: cards/BGGreen/BGCatalyst.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGCatalyst+", 1, (Effect(EffectType.MULTIPLY_POISON, 3, Target.ENEMY),), exhaust=True
)
CARD = CardDefinition(
    "BGCatalyst", 1, (Effect(EffectType.MULTIPLY_POISON, 2, Target.ENEMY),),
    exhaust=True, upgrade=UPGRADED,
)
