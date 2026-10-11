"""Establishment and upgrade; source: cards/BGPurple/BGEstablishment.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.establishment import POWER as ESTABLISHMENT


UPGRADED = CardDefinition("BGEstablishment+", 1, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=ESTABLISHMENT),
), power=True)

CARD = CardDefinition("BGEstablishment", 1, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ESTABLISHMENT),
), power=True, upgrade=UPGRADED)
