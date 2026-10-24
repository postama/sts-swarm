"""Hexaghost's six-turn cycle. Source: monsters/bgexordium/BGHexaghost.java.

The source's executed damage actions and Burn counts determine these moves;
the visual orb activation sequence determines their order.
The bestiary marks every hit and Burn insertion as an area effect. The pinned
mod applies them only to its local player.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..cards.burn import CARD as BURN


def _burns(count: int) -> Effect:
    return Effect(EffectType.ADD_TO_DISCARD, count, Target.ALL_PLAYERS, card=BURN)


def make_hexaghost(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    high_ascension = ascension >= 10
    moves = (
        ScriptedEnemyMove("sear", (
            Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_PLAYERS),
            _burns(2 if high_ascension else 1),
        )),
        ScriptedEnemyMove("flame_charge", (
            Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_PLAYERS),
            Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_PLAYERS),
            _burns(1),
        )),
        ScriptedEnemyMove("ignite", (_burns(2),)),
        ScriptedEnemyMove("strengthen", (
            Effect(EffectType.GAIN_BLOCK, 5, Target.ENEMY),
            Effect(EffectType.DEAL_DAMAGE, 4 if high_ascension else 3,
                   Target.ALL_PLAYERS),
        )),
        ScriptedEnemyMove("sear_again", (
            Effect(EffectType.DEAL_DAMAGE, 3 if high_ascension else 2,
                   Target.ALL_PLAYERS),
            _burns(1),
        )),
        ScriptedEnemyMove("inferno", (
            Effect(EffectType.DEAL_DAMAGE, 3, Target.ALL_PLAYERS),
            Effect(EffectType.DEAL_DAMAGE, 3, Target.ALL_PLAYERS),
            _burns(2),
            Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
        )),
    )
    return EnemyDefinition(f"BGHexaghost{'_a10' if high_ascension else ''}",
                           hp=38 if high_ascension else 36, attack=0,
                           scripted_moves=moves, scripted_loop_start=0)


VARIANTS = tuple(make_hexaghost(ascension) for ascension in (0, 10))
ENEMY = VARIANTS[0]
