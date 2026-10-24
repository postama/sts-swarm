"""Taskmaster ascension variants; source: monsters/bgcity/BGTaskmaster.java
and Bestiary-Monsters.json BGSlaverBoss.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..cards.dazed import CARD as DAZED


def make_taskmaster(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    if ascension >= 12:
        hp, key_suffix, opens_with_dazed = 16, "_a12", True
    elif ascension > 1:
        hp, key_suffix, opens_with_dazed = 15, "_a2", False
    elif ascension == 1:
        hp, key_suffix, opens_with_dazed = 13, "_a1", False
    else:
        hp, key_suffix, opens_with_dazed = 13, "", False

    if ascension == 0:
        moves = (ScriptedEnemyMove("whip_strength", (
            Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_PLAYERS),
            Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
        )),)
    else:
        dazed_strike = ScriptedEnemyMove("scouring_whip", (
            Effect(EffectType.ADD_TO_DRAW_TOP,
                   1 if opens_with_dazed else 2, Target.ALL_PLAYERS, card=DAZED),
            Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
        ))
        moves = ((dazed_strike,) if opens_with_dazed else (
            ScriptedEnemyMove("opening_whip", (
                Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_PLAYERS),
            )), dazed_strike))

    return EnemyDefinition(f"BGSlaverBoss{key_suffix}", hp=hp, attack=0,
                           scripted_moves=moves)


VARIANTS = tuple(make_taskmaster(ascension) for ascension in (0, 1, 2, 12))
ENEMY = VARIANTS[0]
