"""Base and upgraded Leap; source: cards/BGBlue/BGLeap.java.

The printed Block target is any player; the pinned mod targets self.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGLeap+", 1, (Effect(EffectType.GAIN_BLOCK, 3, Target.ANY_PLAYER),)
)
CARD = CardDefinition(
    "BGLeap", 1, (Effect(EffectType.GAIN_BLOCK, 2, Target.ANY_PLAYER),),
    upgrade=UPGRADED,
)
