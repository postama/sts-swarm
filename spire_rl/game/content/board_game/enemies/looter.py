"""Looter's attack and escape sequence; source: monsters/bgexordium/BGLooter.java."""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..powers.thievery import POWER as THIEVERY


def make_looter(ascension: int = 0, *, hardmode: bool = False) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    hp = 10 if hardmode else 7 if ascension >= 7 else 9
    suffix = "_hard" if hardmode else "_a7" if ascension >= 7 else ""
    return EnemyDefinition(
        f"BGLooter{suffix}", hp, 0,
        prebattle_effects=(Effect(EffectType.APPLY_POWER, 2, Target.ENEMY,
                                  power=THIEVERY),),
        scripted_moves=(
            ScriptedEnemyMove("mug", (
                Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
            )),
            ScriptedEnemyMove("lunge", (
                Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
                Effect(EffectType.GAIN_BLOCK, 1, Target.ENEMY),
            )),
            ScriptedEnemyMove("escape", (
                Effect(EffectType.ESCAPE, 0, Target.ENEMY),
            )),
        ),
    )


VARIANTS = (make_looter(), make_looter(7), make_looter(hardmode=True))
ENEMY = VARIANTS[0]
