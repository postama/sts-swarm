"""Darkness and upgrade; source: cards/BGBlue/BGDarkness.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..orbs import DARK

_EFFECTS = (Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=DARK),)

UPGRADED = CardDefinition("BGDarkness+", 0, _EFFECTS)
CARD = CardDefinition("BGDarkness", 1, _EFFECTS, upgrade=UPGRADED)
