"""Bash and upgrade; source: cards/BGRed/BGBash.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.APPLY_VULNERABLE, 1, Target.ENEMY),
    )


UPGRADED = CardDefinition("BGBash+", 2, _effects(4))
CARD = CardDefinition("BGBash", 2, _effects(2), upgrade=UPGRADED)
