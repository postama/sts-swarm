"""Awakened One; source: monsters/bgbeyond/BGAwakenedOne.java.

The first lethal hit clears its powers and queues a hidden Phase 2 summon.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             PowerDefinition, ScriptedEnemyMove,
                             Target)
from ..powers.curiosity import POWER as CURIOSITY
from .awakened_one_phase_two import make_awakened_one_phase_two


_UNAWAKENED = PowerDefinition("Unawakened", (), max_stacks=1,
                              marks_first_defeat_revival=True)


def make_awakened_one(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    late = ascension >= 10
    return EnemyDefinition(
        f"BGAwakenedOne{'_a10' if late else ''}", hp=50, attack=0,
        prebattle_effects=(
            Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=CURIOSITY),
            Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=_UNAWAKENED),
        ),
        scripted_moves=(
            ScriptedEnemyMove("slash", (
                Effect(EffectType.DEAL_DAMAGE, 3, Target.ALL_PLAYERS),
            ), next_move_index=1),
            ScriptedEnemyMove("soul_strike", (
                Effect(EffectType.DEAL_DAMAGE, 6 if late else 5,
                       Target.ALL_PLAYERS),
            ), next_move_index=2),
            ScriptedEnemyMove("double_strike", (
                Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_PLAYERS),
                Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_PLAYERS),
            ), next_move_index=0),
        ),
        on_lethal_effects=(Effect(EffectType.CLEAR_ALL_ENEMY_POWERS, 0,
                                  Target.ENEMY),),
        on_lethal_move=ScriptedEnemyMove("rebirth", (
            Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF,
                   enemy=make_awakened_one_phase_two(ascension),
                   hidden_summoned_enemy=True),
            Effect(EffectType.DEFEAT_SELF, 0, Target.ENEMY),
        )),
        lethal_phase_counts_as_kill=True,
    )


VARIANTS = tuple(make_awakened_one(ascension) for ascension in (0, 10))
ENEMY = VARIANTS[0]
