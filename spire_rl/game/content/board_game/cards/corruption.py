"""Corruption and upgrade; source: cards/BGRed/BGCorruption.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.corruption import POWER as CORRUPTION


_EFFECTS = (Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                   power=CORRUPTION),)


UPGRADED = CardDefinition("BGCorruption+", 2, _EFFECTS, power=True)
CARD = CardDefinition("BGCorruption", 3, _EFFECTS,
                      power=True, upgrade=UPGRADED)
