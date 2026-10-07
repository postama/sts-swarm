"""Wild Strike and upgrade; source: cards/BGRed/BGWildStrike.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from .dazed import CARD as DAZED


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.SELF, card=DAZED),
    )


UPGRADED = CardDefinition("BGWild Strike+", 1, _effects(4), strike=True)
CARD = CardDefinition("BGWild Strike", 1, _effects(3),
                      upgrade=UPGRADED, strike=True)
