"""Base and upgraded Protect; source: cards/BGPurple/BGProtect.java.

The printed Block target is any player; the pinned mod targets self.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGProtect+", 2, (Effect(EffectType.GAIN_BLOCK, 4, Target.ANY_PLAYER),),
    retain=True,
)
CARD = CardDefinition(
    "BGProtect", 2, (Effect(EffectType.GAIN_BLOCK, 3, Target.ANY_PLAYER),),
    retain=True,
    upgrade=UPGRADED,
)
