"""Ball Lightning and upgrade; source: cards/BGBlue/BGBallLightning.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..orbs import LIGHTNING

_CHANNEL = Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=LIGHTNING)

UPGRADED = CardDefinition("BGBallLightning+", 1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY), _CHANNEL,
))
CARD = CardDefinition("BGBallLightning", 1, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY), _CHANNEL,
), upgrade=UPGRADED)
