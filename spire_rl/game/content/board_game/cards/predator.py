"""Predator and upgrade; source: cards/BGGreen/BGPredator.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.DRAW_CARDS, 2, Target.SELF),
    )


UPGRADED = CardDefinition("BGPredator+", 2, _effects(4))
CARD = CardDefinition("BGPredator", 2, _effects(3), upgrade=UPGRADED)
