"""Consume and upgrade; source: cards/BGBlue/BGConsume.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers import ORB_EVOKE

_EFFECTS = (Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ORB_EVOKE),)

UPGRADED = CardDefinition("BGConsume+", 1, _EFFECTS, power=True)
CARD = CardDefinition("BGConsume", 2, _EFFECTS, power=True, upgrade=UPGRADED)
