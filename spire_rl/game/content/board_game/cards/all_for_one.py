"""All for One and upgrade; source: cards/BGBlue/BGAllForOne.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.MOVE_MATCHING_COST_DISCARD_TO_HAND, 0, Target.SELF),
    )


UPGRADED = CardDefinition("BGAllForOne+", 2, _effects(3))
CARD = CardDefinition("BGAllForOne", 2, _effects(2), upgrade=UPGRADED)
