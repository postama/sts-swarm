"""Bouncing Flask and upgrade; source: cards/BGGreen/BGBouncingFlask.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _bounces(count: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.APPLY_POISON, 1, Target.CHOSEN_ENEMY),) * count


UPGRADED = CardDefinition("BGBouncingFlask+", 2, _bounces(3))
CARD = CardDefinition("BGBouncingFlask", 2, _bounces(2), upgrade=UPGRADED)
