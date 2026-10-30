"""Snecko's die moves and Confusion. Source: monsters/bgcity/BGSnecko.java.

The die-selected Confusion amount applies when the intent locks, before the
player's first card play. The simulator has one player, representing that
player as Snecko's row target.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition, EnemyMove,
                             Target)
from ..powers.confusion import POWER as CONFUSION


ENEMY = EnemyDefinition("BGSnecko", hp=23, attack=0,
    prebattle_effects=(Effect(EffectType.APPLY_POWER, -1, Target.PLAYER,
                              power=CONFUSION),), moves=(
    EnemyMove("glare", (1, 2), (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
    ), intent_effects=(
        Effect(EffectType.APPLY_POWER, 2, Target.PLAYER, power=CONFUSION),
    )),
    EnemyMove("bite", (3, 4), (
        Effect(EffectType.DEAL_DAMAGE, 5, Target.PLAYER),
    ), intent_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.PLAYER, power=CONFUSION),
    )),
    EnemyMove("tail", (5, 6), (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
    ), intent_effects=(
        Effect(EffectType.APPLY_POWER, 3, Target.PLAYER, power=CONFUSION),
    )),
))
