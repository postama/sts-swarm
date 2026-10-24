"""Spire Spear's three-move cycle; source: monsters/bgending/BGSpireSpear.java."""

from ....definitions import Effect, EffectType, EnemyDefinition, ScriptedEnemyMove, Target
from ..cards.burn import CARD as BURN
from ..cards.dazed import CARD as DAZED
from ..powers.different_rows import POWER as DIFFERENT_ROWS


ENEMY = EnemyDefinition(
    "BGSpireSpear", 42, 0,
    prebattle_effects=(Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                              power=DIFFERENT_ROWS),),
    scripted_moves=(
        ScriptedEnemyMove("piercer", (
            Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_PLAYERS),
            Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_PLAYERS),
        ), next_move_index=1),
        ScriptedEnemyMove("burn_strike", (
            Effect(EffectType.ADD_TO_DRAW_TOP, 2, Target.ALL_PLAYERS, card=DAZED),
        ), next_move_index=2),
        ScriptedEnemyMove("skewer", (
            Effect(EffectType.DEAL_DAMAGE, 9, Target.ALL_PLAYERS),
        ), next_move_index=0),
    ), scripted_loop_start=0,
    facing_effects_by_move=((
        Effect(EffectType.ADD_TO_DISCARD, 2, Target.PLAYER, card=BURN),
    ),) * 3,
)
