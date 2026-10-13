"""Mugger's attack and escape sequence; source: monsters/bgcity/BGMugger.java."""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..powers.thievery import POWER as THIEVERY


ENEMY = EnemyDefinition(
    "BGMugger", 12, 0,
    prebattle_effects=(Effect(EffectType.APPLY_POWER, 2, Target.ENEMY,
                              power=THIEVERY),),
    scripted_moves=(
        ScriptedEnemyMove("mug", (
            Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
            Effect(EffectType.GAIN_BLOCK, 1, Target.ENEMY),
        )),
        ScriptedEnemyMove("swipe", (
            Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
        )),
        ScriptedEnemyMove("big_swipe", (
            Effect(EffectType.DEAL_DAMAGE, 4, Target.PLAYER),
            Effect(EffectType.GAIN_BLOCK, 2, Target.ENEMY),
        )),
        ScriptedEnemyMove("escape", (
            Effect(EffectType.ESCAPE, 0, Target.ENEMY),
        )),
    ),
)
