"""TURBO and upgrade; source: cards/BGBlue/BGTURBO.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from .dazed import CARD as DAZED


def _effects(energy: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_ENERGY, energy, Target.SELF),
        Effect(EffectType.ADD_TO_DISCARD, 1, Target.SELF, card=DAZED),
    )


UPGRADED = CardDefinition("BGTURBO+", 0, _effects(3), exhaust=True)
CARD = CardDefinition("BGTURBO", 0, _effects(2), exhaust=True, upgrade=UPGRADED)
