"""Offering and upgrade; source: cards/BGRed/BGOffering.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(draw_count: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.LOSE_HP, 1, Target.SELF),
        Effect(EffectType.GAIN_ENERGY, 2, Target.SELF),
        Effect(EffectType.DRAW_CARDS, draw_count, Target.SELF),
    )


UPGRADED = CardDefinition("BGOffering+", 0, _effects(5), exhaust=True)
CARD = CardDefinition("BGOffering", 0, _effects(3), exhaust=True, upgrade=UPGRADED)
