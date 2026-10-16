"""Centurion encounter patterns; source: monsters/bgcity/BGCenturion.java.

BoardGame.java pairs B3 or 3B with a Healer in the second enemy slot.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition, EnemyMove,
                             ScriptedEnemyMove, Target)
from .healer import VARIANTS as HEALER_VARIANTS


PATTERNS = ("B3", "3B")


def make_centurion(pattern: str) -> EnemyDefinition:
    if pattern not in PATTERNS:
        raise ValueError("unsupported Centurion encounter pattern")
    attack = (Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),)
    protect = (Effect(EffectType.GAIN_BLOCK, 3, Target.OTHER_ENEMIES),)
    choices = {"3": ("slash", attack), "B": ("protect_healer", protect)}
    moves = tuple(EnemyMove(choices[code][0],
                            (index * 3 + 1, index * 3 + 2, index * 3 + 3),
                            choices[code][1])
                  for index, code in enumerate(pattern))
    return EnemyDefinition(
        f"BGCenturion_{pattern}", hp=15, attack=0, moves=moves,
        on_ally_defeat_keys=tuple(enemy.key for enemy in HEALER_VARIANTS),
        on_ally_defeat_effects=(Effect(EffectType.GAIN_STRENGTH, 1,
                                       Target.ENEMY),),
        on_ally_defeat_move=ScriptedEnemyMove("fury", attack),
    )


VARIANTS = tuple(make_centurion(pattern) for pattern in PATTERNS)
ENEMY = VARIANTS[0]
