"""Donu's alternating moves; source: monsters/bgbeyond/BGDonu.java.

The bestiary marks the two-hit beam as an area attack; the pinned mod damages
only its local player.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)


def make_donu(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    hp = 55 if ascension >= 10 else 50
    suffix = "_a10" if ascension >= 10 else ""
    return EnemyDefinition(f"BGDonu{suffix}", hp=hp, attack=0,
                           scripted_moves=(
                               ScriptedEnemyMove("circle_of_protection", (
                                   Effect(EffectType.GAIN_STRENGTH, 1,
                                          Target.ALL_ENEMIES),
                               )),
                               ScriptedEnemyMove("beam", (
                                   Effect(EffectType.DEAL_DAMAGE, 3, Target.ALL_PLAYERS),
                                   Effect(EffectType.DEAL_DAMAGE, 3, Target.ALL_PLAYERS),
                               )),
                           ), scripted_loop_start=0)


VARIANTS = tuple(make_donu(ascension) for ascension in (0, 10))
ENEMY = VARIANTS[0]
