"""Shelled Parasite; source: monsters/bgcity/BGShelledParasite.java.

BoardGame.java also pairs it with a summoned Fungi Beast at ascension seven.
The bestiary marks only the third-turn hit as area damage. The pinned mod
applies that hit to its one local player.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..powers.vulnerable_watch_player import POWER as VULNERABLE_WATCH


def make_shelled_parasite(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    late = ascension >= 7
    defend = (Effect(EffectType.GAIN_BLOCK, 2, Target.ENEMY),)
    return EnemyDefinition(
        f"BGShelledParasite{'_a7' if late else ''}",
        hp=16 if late else 18, attack=0,
        scripted_moves=(
            ScriptedEnemyMove("fell", (
                Effect(EffectType.DEAL_DAMAGE, 4, Target.PLAYER),
            ) + defend),
            ScriptedEnemyMove("double_strike", (
                Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
                Effect(EffectType.APPLY_VULNERABLE, 1, Target.PLAYER),
            ) + defend + (
                Effect(EffectType.APPLY_POWER, 1,
                       Target.OTHER_ATTACKING_ENEMIES,
                       power=VULNERABLE_WATCH),
            )),
            ScriptedEnemyMove("life_suck", (
                Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_PLAYERS),
            ) + defend),
        ), scripted_loop_start=1,
    )


VARIANTS = tuple(make_shelled_parasite(ascension) for ascension in (0, 7))
ENEMY = VARIANTS[0]
