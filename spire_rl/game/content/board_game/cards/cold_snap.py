"""Cold Snap and upgrade; source: cards/BGBlue/BGColdSnap.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..orbs import FROST

_CHANNEL = Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=FROST)

UPGRADED = CardDefinition("BGColdSnap+", 2, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY), _CHANNEL,
))
CARD = CardDefinition("BGColdSnap", 2, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY), _CHANNEL,
), upgrade=UPGRADED)
