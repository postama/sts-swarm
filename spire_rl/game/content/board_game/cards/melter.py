"""Melter and upgrade; source: cards/BGBlue/BGMelter.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.REMOVE_BLOCK, 0, Target.ENEMY),
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
    )


UPGRADED = CardDefinition("BGMelter+", 1, _effects(3))
CARD = CardDefinition("BGMelter", 1, _effects(2), upgrade=UPGRADED)
