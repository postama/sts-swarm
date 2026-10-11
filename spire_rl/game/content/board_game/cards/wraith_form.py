"""Wraith Form and upgrade; source: cards/BGGreen/BGWraithForm.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.invincible_player import POWER as INVINCIBLE_PLAYER
from ..powers.wraith_form import POWER as WRAITH_FORM_POWER


def _effects(rounds: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF,
               power=INVINCIBLE_PLAYER),
        Effect(EffectType.APPLY_TIMED_POWER, rounds, Target.SELF,
               power=WRAITH_FORM_POWER),
    )


UPGRADED = CardDefinition("BGWraithForm+", 3, _effects(3),
                          power=True, card_kind=CardKind.POWER)
CARD = CardDefinition("BGWraithForm", 3, _effects(2),
                      power=True, card_kind=CardKind.POWER, upgrade=UPGRADED)
