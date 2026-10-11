"""Foresight and upgrade; source: cards/BGPurple/BGForesight.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.foresight import POWER


UPGRADED = CardDefinition("BGForesight+", 1, (
    Effect(EffectType.APPLY_POWER, 4, Target.SELF, power=POWER),
), power=True, card_kind=CardKind.POWER)

CARD = CardDefinition("BGForesight", 1, (
    Effect(EffectType.APPLY_POWER, 3, Target.SELF, power=POWER),
), upgrade=UPGRADED, power=True, card_kind=CardKind.POWER)
