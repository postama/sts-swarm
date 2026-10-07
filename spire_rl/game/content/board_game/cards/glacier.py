"""Glacier and upgrade; source: cards/BGBlue/BGGlacier.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..orbs import FROST

_CHANNEL = Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=FROST)

UPGRADED = CardDefinition("BGGlacier+", 2, (
    Effect(EffectType.GAIN_BLOCK, 3, Target.SELF), _CHANNEL,
))
CARD = CardDefinition("BGGlacier", 2, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF), _CHANNEL,
), upgrade=UPGRADED)
