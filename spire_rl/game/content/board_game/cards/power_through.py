"""Power Through and upgrade; source: cards/BGRed/BGPowerThrough.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from .dazed import CARD as DAZED


def _effects(block: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_BLOCK, block, Target.SELF),
        Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.SELF, card=DAZED),
    )


UPGRADED = CardDefinition("BGPower Through+", 1, _effects(4))
CARD = CardDefinition("BGPower Through", 1, _effects(3), upgrade=UPGRADED)
