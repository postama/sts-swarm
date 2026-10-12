"""Malaise and upgrade; Source: cards/BGGreen/BGMalaise.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


def _effects(bonus: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.APPLY_WEAK, bonus, Target.ENEMY,
               x_amount_per_energy=1),
        Effect(EffectType.APPLY_POISON, bonus, Target.ENEMY,
               x_amount_per_energy=1),
    )


UPGRADED = CardDefinition("BGMalaise+", -1, _effects(1), exhaust=True,
                          card_kind=CardKind.SKILL)
CARD = CardDefinition("BGMalaise", -1, _effects(0), exhaust=True,
                      card_kind=CardKind.SKILL, upgrade=UPGRADED)
