"""Carve Reality and upgrade; source: cards/BGPurple/BGCarveReality.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.DEAL_DAMAGE, damage, Target.OTHER_ENEMY),
    )


UPGRADED = CardDefinition("BGCarveReality+", 2, _effects(4))
CARD = CardDefinition("BGCarveReality", 2, _effects(3), upgrade=UPGRADED)
