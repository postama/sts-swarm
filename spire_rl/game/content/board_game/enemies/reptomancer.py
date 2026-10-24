"""Reptomancer; source: monsters/bgbeyond/BGReptomancer.java.

The source's two dagger positions are persistent summon slots. Its next intent
is chosen after each attack according to whether either dagger remains alive.
The bestiary marks every attack and the higher-Ascension Dazed as area effects.
The pinned mod applies them only to its local player.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..cards.dazed import CARD as DAZED
from .snake_dagger import ENEMY as SNAKE_DAGGER


_SUMMON_DAGGERS = Effect(
    EffectType.SUMMON_ENEMY, 2, Target.SELF,
    enemy_options=(SNAKE_DAGGER, SNAKE_DAGGER),
    summon_slot_group="reptomancer_daggers",
)


def make_reptomancer(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    if ascension >= 12:
        hp, suffix = 42, "_a12"
    elif ascension >= 1:
        hp, suffix = 40, "_a1"
    else:
        hp, suffix = 35, ""
    if ascension == 0:
        first = (
            Effect(EffectType.DEAL_DAMAGE, 3, Target.ALL_PLAYERS),
            Effect(EffectType.DEAL_DAMAGE, 3, Target.ALL_PLAYERS),
        )
        second = (Effect(EffectType.DEAL_DAMAGE, 7, Target.ALL_PLAYERS),)
    else:
        first = (
            Effect(EffectType.DEAL_DAMAGE, 7, Target.ALL_PLAYERS),
            Effect(EffectType.ADD_TO_DRAW_TOP, 2 if ascension >= 12 else 1,
                   Target.ALL_PLAYERS, card=DAZED),
        )
        second = (
            Effect(EffectType.DEAL_DAMAGE, 4, Target.ALL_PLAYERS),
            Effect(EffectType.DEAL_DAMAGE, 4, Target.ALL_PLAYERS),
            Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
        )
    return EnemyDefinition(
        f"BGReptomancer{suffix}", hp=hp, attack=0,
        scripted_moves=(
            ScriptedEnemyMove("summon_daggers", (_SUMMON_DAGGERS,),
                              next_move_index=1),
            ScriptedEnemyMove("snake_strike" if ascension == 0 else "big_bite",
                              first, next_if_summons_alive=2,
                              next_if_no_summons=0),
            ScriptedEnemyMove("bite" if ascension == 0 else "buff_strike",
                              second, next_move_index=0),
        ),
    )


VARIANTS = tuple(make_reptomancer(ascension) for ascension in (0, 1, 12))
ENEMY = VARIANTS[0]
