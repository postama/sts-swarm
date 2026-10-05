"""Base and upgraded Protect; source: cards/BGPurple/BGProtect.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGProtect+", 2, (Effect(EffectType.GAIN_BLOCK, 4, Target.SELF),),
    retain=True,
)
CARD = CardDefinition(
    "BGProtect", 2, (Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),),
    retain=True,
    upgrade=UPGRADED,
)
