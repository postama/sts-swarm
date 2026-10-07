"""Berserk and upgrade; source: cards/BGRed/BGBerserk.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.berserk import POWER as BERSERK


UPGRADED = CardDefinition("BGBerserk+", 1, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=BERSERK),
), power=True)
CARD = CardDefinition("BGBerserk", 1, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=BERSERK),
), upgrade=UPGRADED, power=True)
