"""Leg Sweep and upgrade; source: cards/BGGreen/BGLegSweep.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(block: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_BLOCK, block, Target.SELF),
        Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY),
    )


UPGRADED = CardDefinition("BGLegSweep+", 2, _effects(4))
CARD = CardDefinition("BGLegSweep", 2, _effects(3), upgrade=UPGRADED)
