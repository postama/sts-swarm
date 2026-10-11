"""Simmering Fury and upgrade; source: cards/BGPurple/BGSimmeringFury.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.simmering_fury import POWER as SIMMERING_FURY


UPGRADED = CardDefinition("BGSimmeringFury+", 2, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=SIMMERING_FURY),
), power=True, card_kind=CardKind.POWER)

CARD = CardDefinition("BGSimmeringFury", 2, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=SIMMERING_FURY),
), upgrade=UPGRADED, power=True, card_kind=CardKind.POWER)
