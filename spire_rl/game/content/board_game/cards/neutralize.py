"""Neutralize and upgrade; source: cards/BGGreen/BGNeutralize.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY),
    )


UPGRADED = CardDefinition("BGNeutralize+", 0, _effects(2))
CARD = CardDefinition("BGNeutralize", 0, _effects(1), upgrade=UPGRADED)
