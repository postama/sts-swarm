"""Headbutt and upgrade; source: cards/BGRed/BGHeadbutt.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.MOVE_CHOSEN_DISCARD_TO_DRAW_TOP, 1, Target.SELF),
    )


UPGRADED = CardDefinition("BGHeadbutt+", 1, _effects(3))
CARD = CardDefinition("BGHeadbutt", 1, _effects(2), upgrade=UPGRADED)
