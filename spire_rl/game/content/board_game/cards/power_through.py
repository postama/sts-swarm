"""Power Through and upgrade; source: cards/BGRed/BGPowerThrough.java.

The printed Block target is any player; the pinned mod uses self and marks
any-player targeting as a TODO.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target
from .dazed import CARD as DAZED


def _effects(block: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_BLOCK, block, Target.ANY_PLAYER),
        Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.SELF, card=DAZED),
    )


UPGRADED = CardDefinition("BGPower Through+", 1, _effects(4))
CARD = CardDefinition("BGPower Through", 1, _effects(3), upgrade=UPGRADED)
