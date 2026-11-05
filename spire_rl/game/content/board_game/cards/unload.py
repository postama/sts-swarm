"""Unload; source: cards/BGGreen/BGUnload.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from .shiv_surrogate import CARD as SHIV


def _effects(shiv_bonus: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
        Effect(EffectType.THROW_ALL_SHIVS, shiv_bonus,
               Target.CHOSEN_ENEMY, card=SHIV),
    )


UPGRADED = CardDefinition("BGUnload+", 1, _effects(2), card_kind=CardKind.ATTACK)
CARD = CardDefinition("BGUnload", 1, _effects(1), upgrade=UPGRADED,
                      card_kind=CardKind.ATTACK)
