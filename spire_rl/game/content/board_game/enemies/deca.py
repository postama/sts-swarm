"""Deca's alternating moves; source: monsters/bgbeyond/BGDeca.java.

The bestiary marks both the beam and status move as area effects; the pinned
mod applies them only to its local player.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..cards.dazed import CARD as DAZED
from ..cards.slimed import CARD as SLIMED


def make_deca(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    hp = 55 if ascension >= 10 else 50
    slime_amount = 2 if ascension >= 10 else 1
    suffix = "_a10" if ascension >= 10 else ""
    return EnemyDefinition(f"BGDeca{suffix}", hp=hp, attack=0,
                           scripted_moves=(
                               ScriptedEnemyMove("beam", (
                                   Effect(EffectType.DEAL_DAMAGE, 3, Target.ALL_PLAYERS),
                                   Effect(EffectType.DEAL_DAMAGE, 3, Target.ALL_PLAYERS),
                               )),
                               ScriptedEnemyMove("square_of_protection", (
                                   Effect(EffectType.ADD_TO_DRAW_TOP, 1,
                                          Target.ALL_PLAYERS, card=DAZED),
                                   Effect(EffectType.ADD_TO_DISCARD, slime_amount,
                                          Target.ALL_PLAYERS, card=SLIMED),
                               )),
                           ), scripted_loop_start=0)


VARIANTS = tuple(make_deca(ascension) for ascension in (0, 10))
ENEMY = VARIANTS[0]
