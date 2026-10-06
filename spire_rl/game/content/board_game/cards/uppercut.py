"""Uppercut and upgrade; source: cards/BGRed/BGUppercut.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(vulnerable: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
        Effect(EffectType.APPLY_VULNERABLE, vulnerable, Target.ENEMY),
        Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY),
    )


UPGRADED = CardDefinition("BGUppercut+", 2, _effects(2))
CARD = CardDefinition("BGUppercut", 2, _effects(1), upgrade=UPGRADED)
