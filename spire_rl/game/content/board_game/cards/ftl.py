"""FTL and upgrade; source: cards/BGBlue/BGFTL.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.DRAW_CARDS_IF_FIRST_PLAY, 1, Target.SELF),
    )


UPGRADED = CardDefinition("BGFTL+", 0, _effects(2))
CARD = CardDefinition("BGFTL", 0, _effects(1), upgrade=UPGRADED)
