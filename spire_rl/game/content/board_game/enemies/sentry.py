"""Sentry encounter patterns; source: monsters/bgexordium/BGSentry.java.

BoardGame.java registers 3D, D3, and 2D. From ascension one, 2D changes
to a fixed Dazed, attack, double-Dazed sequence. Bestiary-Monsters.json marks
its opening Dazed as area effect from Ascension 12; pinned Java leaves this
targeting change as a TODO.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition, EnemyMove,
                             ScriptedEnemyMove, Target)
from ..cards.dazed import CARD as DAZED


PATTERNS = ("3D", "D3", "2D")


def make_sentry(pattern: str, ascension: int = 0) -> EnemyDefinition:
    if pattern not in PATTERNS or not 0 <= ascension <= 20:
        raise ValueError("invalid Sentry pattern or ascension")
    hp = (7 if pattern == "D3" or (pattern == "2D" and ascension == 0)
          else 9 if pattern == "2D" and ascension >= 12 else 8)
    suffix = "_a12" if pattern == "2D" and ascension >= 12 else (
        "_a1" if pattern == "2D" and ascension >= 1 else "")
    key = f"BGSentry_{pattern}{suffix}"
    daze = (Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.PLAYER, card=DAZED),)
    if pattern == "2D" and ascension >= 1:
        opening_daze = (Effect(EffectType.ADD_TO_DRAW_TOP, 1,
                               Target.ALL_PLAYERS if ascension >= 12 else Target.PLAYER,
                               card=DAZED),)
        return EnemyDefinition(key, hp=hp, attack=0, scripted_moves=(
            ScriptedEnemyMove("opening_daze", opening_daze),
            ScriptedEnemyMove("beam", (Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),)),
            ScriptedEnemyMove("double_daze", (
                Effect(EffectType.ADD_TO_DRAW_TOP, 2, Target.PLAYER, card=DAZED),
            )),
        ), scripted_loop_start=1)

    choices = {
        "2": ("beam_2", (Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),)),
        "3": ("beam_3", (Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),)),
        "D": ("daze", daze),
    }
    moves = tuple(EnemyMove(choices[code][0], (3 * index + 1,
                                                3 * index + 2,
                                                3 * index + 3),
                            choices[code][1]) for index, code in enumerate(pattern))
    return EnemyDefinition(key, hp=hp, attack=0, moves=moves)


VARIANTS = (make_sentry("3D"), make_sentry("D3"), make_sentry("2D"),
            make_sentry("2D", 1), make_sentry("2D", 12))
ENEMY = VARIANTS[1]
