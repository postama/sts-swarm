"""Base and upgraded Impervious; source: cards/BGRed/BGImpervious.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGImpervious+", 2, (Effect(EffectType.GAIN_BLOCK, 8, Target.SELF),),
    exhaust=True,
)
CARD = CardDefinition(
    "BGImpervious", 2, (Effect(EffectType.GAIN_BLOCK, 6, Target.SELF),),
    exhaust=True,
    upgrade=UPGRADED,
)
