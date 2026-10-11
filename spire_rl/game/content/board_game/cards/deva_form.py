"""Deva Form and upgrade; source: cards/BGPurple/BGDevaForm.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.deva_form import POWER


UPGRADED = CardDefinition("BGDevaForm+", 2, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER),
), power=True, card_kind=CardKind.POWER)

CARD = CardDefinition("BGDevaForm", 2, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),
), upgrade=UPGRADED, power=True, card_kind=CardKind.POWER)
