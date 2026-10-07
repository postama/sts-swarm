"""Zap and upgrade; source: cards/BGBlue/BGZap.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..orbs import LIGHTNING

_EFFECTS = (Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=LIGHTNING),)

UPGRADED = CardDefinition("BGZap+", 0, _EFFECTS)
CARD = CardDefinition("BGZap", 1, _EFFECTS, upgrade=UPGRADED)
