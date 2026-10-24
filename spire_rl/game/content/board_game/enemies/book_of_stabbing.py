"""Book of Stabbing; source: monsters/bgcity/BGBookOfStabbing.java.

The bestiary marks its two-hit move as area damage, while the large stab is
single-target. The pinned mod applies both to its one local player.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..powers.painful_stabs import POWER as PAINFUL_STABS


def make_book_of_stabbing(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    hp = 36 if ascension >= 12 else 35 if ascension >= 1 else 30
    big_damage = 4 if ascension >= 12 else 3
    double_stab = ScriptedEnemyMove("double_stab", (
        Effect(EffectType.REMOVE_POWER, 0, Target.ENEMY, power=PAINFUL_STABS),
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_PLAYERS),
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=PAINFUL_STABS),
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_PLAYERS),
        Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
    ))
    big_stab = ScriptedEnemyMove("big_stab", (
        Effect(EffectType.DEAL_DAMAGE, big_damage, Target.PLAYER),
        Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
    ))
    moves = ((big_stab, double_stab) if ascension >= 1 else
             (double_stab, big_stab))
    return EnemyDefinition(f"BGBookOfStabbing{'_a12' if ascension >= 12 else '_a1' if ascension >= 1 else ''}",
                           hp=hp, attack=0, prebattle_effects=(
                               Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                                      power=PAINFUL_STABS),
                           ), scripted_moves=moves, scripted_loop_start=0)


VARIANTS = tuple(make_book_of_stabbing(ascension) for ascension in (0, 1, 12))
ENEMY = VARIANTS[0]
