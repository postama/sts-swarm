"""Battle Trance and upgrade; source: cards/BGRed/BGBattleTrance.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(draw_count: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DRAW_CARDS, draw_count, Target.SELF),
        Effect(EffectType.PREVENT_DRAW, 1, Target.SELF),
    )


UPGRADED = CardDefinition("BGBattle Trance+", 0, _effects(4))
CARD = CardDefinition("BGBattle Trance", 0, _effects(3), upgrade=UPGRADED)
