"""Clothesline and upgrade; source: cards/BGRed/BGClothesline.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
        Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY),
    )


UPGRADED = CardDefinition("BGClothesline+", 2, _effects(4))
CARD = CardDefinition("BGClothesline", 2, _effects(3), upgrade=UPGRADED)
