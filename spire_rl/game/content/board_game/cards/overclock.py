"""Overclock and upgrade; source: cards/BGBlue/BGOverclock.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from .dazed import CARD as DAZED


def _effects(draw_count: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DRAW_CARDS, draw_count, Target.SELF),
        Effect(EffectType.ADD_TO_DISCARD, 1, Target.SELF, card=DAZED),
    )


UPGRADED = CardDefinition("BGOverclock+", 0, _effects(3))
CARD = CardDefinition("BGOverclock", 0, _effects(2), upgrade=UPGRADED)
