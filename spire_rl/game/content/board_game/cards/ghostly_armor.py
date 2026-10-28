"""Ghostly Armor and upgrade; source: cards/BGRed/BGGhostlyArmor.java.

The printed Block target is any player; the pinned mod targets self.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGGhostly Armor+", 1, (Effect(EffectType.GAIN_BLOCK, 3, Target.ANY_PLAYER),),
    ethereal=True,
)
CARD = CardDefinition(
    "BGGhostly Armor", 1, (Effect(EffectType.GAIN_BLOCK, 2, Target.ANY_PLAYER),),
    ethereal=True, upgrade=UPGRADED,
)
