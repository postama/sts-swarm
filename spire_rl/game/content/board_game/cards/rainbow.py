"""Rainbow and upgrade; source: cards/BGBlue/BGRainbow.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..orbs import DARK, FROST, LIGHTNING

_EFFECTS = tuple(
    Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=orb)
    for orb in (LIGHTNING, FROST, DARK)
)

UPGRADED = CardDefinition("BGRainbow+", 2, _EFFECTS)
CARD = CardDefinition("BGRainbow", 2, _EFFECTS, exhaust=True, upgrade=UPGRADED)
