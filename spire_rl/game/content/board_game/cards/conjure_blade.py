"""Conjure Blade and upgrade; Source: cards/BGPurple/BGConjureBlade.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.conjure_blade import POWER as CONJURE_BLADE


def _effects(bonus: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.APPLY_POWER, bonus, Target.SELF,
                   power=CONJURE_BLADE, x_amount_per_energy=1),)


UPGRADED = CardDefinition("BGConjureBlade+", -1, _effects(2),
                          power=True, card_kind=CardKind.POWER)
CARD = CardDefinition("BGConjureBlade", -1, _effects(1), upgrade=UPGRADED,
                      power=True, card_kind=CardKind.POWER)
