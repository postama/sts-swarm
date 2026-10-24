"""Spire Shield's three-move cycle; source: monsters/bgending/BGSpireShield.java."""

from ....definitions import Effect, EffectType, EnemyDefinition, ScriptedEnemyMove, Target
from ..powers.different_rows import POWER as DIFFERENT_ROWS
from ..powers.surrounded import POWER as SURROUNDED
from ..powers.zero_damage import POWER as ZERO_DAMAGE


ENEMY = EnemyDefinition(
    "BGSpireShield", 30, 0,
    prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.PLAYER, power=SURROUNDED),
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=DIFFERENT_ROWS),
    ),
    scripted_moves=(
        ScriptedEnemyMove("fortify", (
            Effect(EffectType.GAIN_BLOCK, 20, Target.ENEMY),
        ), next_move_index=1),
        ScriptedEnemyMove("bash", (
            Effect(EffectType.DEAL_DAMAGE, 8, Target.ALL_PLAYERS),
        ), next_move_index=2),
        ScriptedEnemyMove("strengthen", (
            Effect(EffectType.GAIN_STRENGTH, 2, Target.ALL_ENEMIES),
        ), next_move_index=0),
    ), scripted_loop_start=0,
    facing_effects_by_move=(
        (Effect(EffectType.LOSE_ENERGY, 1, Target.SELF),),
        (Effect(EffectType.PREVENT_DRAW, 0, Target.SELF),),
        (Effect(EffectType.APPLY_POWER, 1, Target.PLAYER,
                power=ZERO_DAMAGE),),
    ),
)
