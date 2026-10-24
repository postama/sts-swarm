"""Chosen HP variants; source: monsters/bgcity/BGChosen.java.

BoardGame.java uses 14 HP with Cultist and 16 HP with Byrd.
The bestiary marks the opening damage and Dazed as area effects; later moves
target one player. The pinned mod applies the opener only to its local player.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..cards.dazed import CARD as DAZED


def make_chosen(hp: int = 14) -> EnemyDefinition:
    if hp not in (14, 16):
        raise ValueError("unsupported Chosen encounter HP")
    key = "BGChosen" if hp == 14 else "BGChosen_hp16"
    return EnemyDefinition(key, hp=hp, attack=0, scripted_moves=(
        ScriptedEnemyMove("opening_hex", (
            Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_PLAYERS),
            Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.ALL_PLAYERS, card=DAZED),
        )),
        ScriptedEnemyMove("hex_strike", (
            Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
            Effect(EffectType.ADD_TO_DRAW_TOP, 2, Target.PLAYER, card=DAZED),
        )),
        ScriptedEnemyMove("strengthen_strike", (
            Effect(EffectType.DEAL_DAMAGE, 5, Target.PLAYER),
            Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
        )),
    ), scripted_loop_start=1)


VARIANTS = (make_chosen(), make_chosen(16))
ENEMY = VARIANTS[0]
