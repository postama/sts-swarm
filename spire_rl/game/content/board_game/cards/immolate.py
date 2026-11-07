"""Immolate and upgrade; source: cards/BGRed/BGImmolate.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from .dazed import CARD as DAZED


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.CHOSEN_ENEMY_ROW),
        Effect(EffectType.ADD_TO_DRAW_TOP, 2, Target.SELF, card=DAZED),
    )


UPGRADED = CardDefinition("BGImmolate+", 2, _effects(7))
CARD = CardDefinition("BGImmolate", 2, _effects(5), upgrade=UPGRADED)
