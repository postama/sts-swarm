"""Fusion and upgrade; source: cards/BGBlue/BGFusion.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers import ENERGY_UP

_EFFECTS = (Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ENERGY_UP),)

UPGRADED = CardDefinition("BGFusion+", 1, _EFFECTS, power=True)
CARD = CardDefinition("BGFusion", 2, _EFFECTS, power=True, upgrade=UPGRADED)
