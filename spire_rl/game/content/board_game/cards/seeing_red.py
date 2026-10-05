"""Base Seeing Red; source: cards/BGRed/BGSeeingRed.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGSeeing Red+", 0, (Effect(EffectType.GAIN_ENERGY, 2, Target.SELF),),
    exhaust=True,
)

CARD = CardDefinition(
    "BGSeeing Red", 1, (Effect(EffectType.GAIN_ENERGY, 2, Target.SELF),),
    exhaust=True, upgrade=UPGRADED,
)
