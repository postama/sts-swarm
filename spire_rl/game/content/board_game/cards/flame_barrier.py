"""Flame Barrier; source: cards/BGRed/BGFlameBarrier.java.

The source's action deals Thorns damage immediately from declared attack hits.
"""

from ....definitions import CardDefinition, CardKind, DamageKind, Effect, EffectType, Target


def _effects(block: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_BLOCK, block, Target.SELF),
        Effect(EffectType.DEAL_DAMAGE_PER_ENEMY_INTENDED_HIT, 1,
               Target.ALL_ENEMIES, damage_kind=DamageKind.THORNS),
    )


UPGRADED = CardDefinition("BGFlame Barrier+", 2, _effects(4),
                          card_kind=CardKind.SKILL)
CARD = CardDefinition("BGFlame Barrier", 2, _effects(3),
                      card_kind=CardKind.SKILL, upgrade=UPGRADED)
