"""Cut Through Fate and upgrade; source: cards/BGPurple/BGCutThroughFate.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int, scry_count: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.SCRY, scry_count, Target.SELF),
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    )


UPGRADED = CardDefinition("BGCutThroughFate+", 1, _effects(2, 3))
CARD = CardDefinition("BGCutThroughFate", 1, _effects(1, 2), upgrade=UPGRADED)
