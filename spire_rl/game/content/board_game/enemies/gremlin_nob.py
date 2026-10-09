"""Gremlin Nob ascension variants; source: monsters/bgexordium/BGGremlinNob.java."""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..powers.anger import POWER as ANGER


def make_gremlin_nob(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    if ascension >= 12:
        hp, suffix = 19, "_a12"
    elif ascension >= 1:
        hp, suffix = 17, "_a1"
    else:
        hp, suffix = 14, ""

    opening = (Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=ANGER),)
    if ascension >= 12:
        opening += (Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),)
    attack = (Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),)
    if ascension >= 1:
        attack += (Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),)
    return EnemyDefinition(f"BGGremlinNob{suffix}", hp=hp, attack=0,
                           scripted_moves=(
                               ScriptedEnemyMove("bellow", opening),
                               ScriptedEnemyMove("smash", attack),
                           ))


VARIANTS = tuple(make_gremlin_nob(ascension) for ascension in (0, 1, 12))
ENEMY = VARIANTS[0]
