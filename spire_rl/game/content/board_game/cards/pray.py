"""Pray and upgrade; source: cards/BGPurple/BGPray.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(miracles: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_MIRACLES, miracles, Target.SELF),
        Effect(EffectType.DRAW_CARDS, 2, Target.SELF),
        Effect(EffectType.PREVENT_DRAW, 1, Target.SELF),
    )


UPGRADED = CardDefinition("BGPray+", 1, _effects(2))
CARD = CardDefinition("BGPray", 1, _effects(1), upgrade=UPGRADED)
