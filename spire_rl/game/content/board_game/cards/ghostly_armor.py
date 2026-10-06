"""Ghostly Armor and upgrade; source: cards/BGRed/BGGhostlyArmor.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGGhostly Armor+", 1, (Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),),
    ethereal=True,
)
CARD = CardDefinition(
    "BGGhostly Armor", 1, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),),
    ethereal=True, upgrade=UPGRADED,
)
