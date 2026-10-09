"""Infinite Blades; source: cards/BGGreen/BGInfiniteBlades.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.infinite_blades import POWER as INFINITE_BLADES


UPGRADED = CardDefinition("BGInfinite Blades+", 1, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=INFINITE_BLADES),
), power=True, card_kind=CardKind.POWER)

CARD = CardDefinition("BGInfinite Blades", 1, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=INFINITE_BLADES),
), upgrade=UPGRADED, power=True, card_kind=CardKind.POWER)
