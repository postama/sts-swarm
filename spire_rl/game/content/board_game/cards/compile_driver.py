"""Compile Driver and upgrade; source: cards/BGBlue/BGCompileDriver.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.DRAW_PER_ORB_TYPE, 1, Target.SELF),
    )


UPGRADED = CardDefinition("BGCompileDriver+", 1, _effects(2))
CARD = CardDefinition("BGCompileDriver", 1, _effects(1), upgrade=UPGRADED)
