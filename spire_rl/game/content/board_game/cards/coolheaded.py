"""Coolheaded and upgrade; source: cards/BGBlue/BGCoolheaded.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..orbs import FROST

_CHANNEL = Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=FROST)

UPGRADED = CardDefinition("BGCoolheaded+", 1, (
    _CHANNEL, Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
))
CARD = CardDefinition("BGCoolheaded", 1, (_CHANNEL,), upgrade=UPGRADED)
