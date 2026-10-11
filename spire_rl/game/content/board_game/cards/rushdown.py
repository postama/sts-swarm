"""Rushdown and upgrade; source: cards/BGPurple/BGRushdown.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.rushdown import POWER as RUSHDOWN


UPGRADED = CardDefinition("BGRushdown+", 1, (
    Effect(EffectType.APPLY_POWER, 3, Target.SELF, power=RUSHDOWN),
), power=True, card_kind=CardKind.POWER)

CARD = CardDefinition("BGRushdown", 1, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=RUSHDOWN),
), upgrade=UPGRADED, power=True, card_kind=CardKind.POWER)
