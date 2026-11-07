"""Sweeping Beam and upgrade; source: cards/BGBlue/BGSweepingBeam.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.CHOSEN_ENEMY_ROW),
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    )


UPGRADED = CardDefinition("BGSweepingBeam+", 1, _effects(2))
CARD = CardDefinition("BGSweepingBeam", 1, _effects(1), upgrade=UPGRADED)
