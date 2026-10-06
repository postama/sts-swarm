"""Poisoned Stab and upgrade; source: cards/BGGreen/BGPoisonedStab.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(poison: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
        Effect(EffectType.APPLY_POISON, poison, Target.ENEMY),
    )


UPGRADED = CardDefinition("BGPoisonedStab+", 1, _effects(2), exhaust=True)
CARD = CardDefinition("BGPoisonedStab", 1, _effects(1), exhaust=True, upgrade=UPGRADED)
