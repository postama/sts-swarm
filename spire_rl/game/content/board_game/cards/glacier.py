"""Glacier and upgrade; source: cards/BGBlue/BGGlacier.java.

The printed upgrade can give Block to any player; the pinned mod targets self.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..orbs import FROST

_CHANNEL = Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=FROST)

UPGRADED = CardDefinition("BGGlacier+", 2, (
    Effect(EffectType.GAIN_BLOCK, 3, Target.ANY_PLAYER), _CHANNEL,
))
CARD = CardDefinition("BGGlacier", 2, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF), _CHANNEL,
), upgrade=UPGRADED)
