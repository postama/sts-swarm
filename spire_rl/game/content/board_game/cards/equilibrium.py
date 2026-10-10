"""Equilibrium and upgrade; source: cards/BGBlue/BGEquilibrium.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.temporary_retain_cards import POWER as TEMPORARY_RETAIN


def _effects(block: int, retain: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_BLOCK, block, Target.SELF),
        Effect(EffectType.APPLY_POWER, retain, Target.SELF,
               power=TEMPORARY_RETAIN),
    )


UPGRADED = CardDefinition("BGEquilibrium+", 2, _effects(4, 2),
                          card_kind=CardKind.SKILL)
CARD = CardDefinition("BGEquilibrium", 2, _effects(3, 1),
                      card_kind=CardKind.SKILL, upgrade=UPGRADED)
