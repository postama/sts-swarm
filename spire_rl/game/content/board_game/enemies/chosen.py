"""Chosen; source: monsters/bgcity/BGChosen.java."""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..cards.dazed import CARD as DAZED


ENEMY = EnemyDefinition("BGChosen", hp=14, attack=0, scripted_moves=(
    ScriptedEnemyMove("opening_hex", (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
        Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.PLAYER, card=DAZED),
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
