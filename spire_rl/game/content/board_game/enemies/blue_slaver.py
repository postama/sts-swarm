"""Blue Slaver encounter patterns; source: monsters/bgexordium/BGBlueSlaver.java.

BoardGame.java uses the default W2d and a W3D monster-pool variant.
"""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target
from ..cards.dazed import CARD as DAZED


PATTERNS = ("W2d", "W3D")


def make_blue_slaver(pattern: str) -> EnemyDefinition:
    if pattern not in PATTERNS:
        raise ValueError("invalid Blue Slaver encounter pattern")
    choices = {
        "d": ("stab_2_dazed", (
            Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
            Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.PLAYER, card=DAZED),
        )),
        "D": ("stab_3_dazed", (
            Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
            Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.PLAYER, card=DAZED),
        )),
        "W": ("rake_weak", (
            Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
            Effect(EffectType.APPLY_WEAK, 1, Target.PLAYER),
        )),
        "2": ("sweep_2", (Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),)),
        "3": ("sweep_3", (Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),)),
    }
    moves = tuple(EnemyMove(choices[code][0], (2 * index + 1, 2 * index + 2),
                            choices[code][1]) for index, code in enumerate(pattern))
    return EnemyDefinition(f"BGBlueSlaver_{pattern}", hp=10, attack=0, moves=moves)


VARIANTS = tuple(make_blue_slaver(pattern) for pattern in PATTERNS)
ENEMY = VARIANTS[0]
