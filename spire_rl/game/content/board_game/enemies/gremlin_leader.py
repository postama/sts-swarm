"""Gremlin Leader; source: monsters/bgcity/BGGremlinLeader.java.

The opening and Rally use BGSpawnTwoGremlinsForGremlinLeaderAction.java's
fixed two slots. Their types come from BGExordium.pickTwoGremlins.
The bestiary marks both Leader attacks as area damage; the pinned mod damages
only its local player.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from .angry_gremlin import TEAM_OPTIONS


_RALLY = Effect(EffectType.SUMMON_ENEMY, 2, Target.SELF,
                enemy_options=TEAM_OPTIONS, summon_slot_group="leader_gremlins")


def make_gremlin_leader(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    if ascension >= 12:
        hp, suffix = 40, "_a12"
    elif ascension >= 1:
        hp, suffix = 35, "_a1"
    else:
        hp, suffix = 30, ""
    encourage = (
        Effect(EffectType.DEAL_DAMAGE, 3 if ascension >= 1 else 2,
               Target.ALL_PLAYERS),
        Effect(EffectType.GAIN_STRENGTH, 1, Target.ALL_ENEMIES),
        Effect(EffectType.GAIN_BLOCK, 1, Target.ALL_ENEMIES),
    )
    rally = (_RALLY,)
    if ascension >= 12:
        rally += (Effect(EffectType.GAIN_STRENGTH, 1, Target.ALL_ENEMIES),)
    return EnemyDefinition(
        f"BGGremlinLeader{suffix}", hp=hp, attack=0,
        prebattle_effects=(_RALLY,),
        scripted_moves=(
            ScriptedEnemyMove("encourage", encourage),
            ScriptedEnemyMove("stab", (
                Effect(EffectType.DEAL_DAMAGE, 5, Target.ALL_PLAYERS),
            )),
            ScriptedEnemyMove("rally", rally),
        ), scripted_loop_start=0,
    )


VARIANTS = tuple(make_gremlin_leader(ascension) for ascension in (0, 1, 12))
ENEMY = VARIANTS[0]
