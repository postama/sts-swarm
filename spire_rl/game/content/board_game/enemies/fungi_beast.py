"""Fungi Beast encounter variants; source: monsters/bgexordium/BGFungiBeast.java.

BoardGame.java uses 21S and S21 in the two-beast encounter, and s2! for
the summoned beast. The bestiary marks 1 as an area attack and ! as a
single-target attack. The pinned Java implementation has a TODO for that.
"""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target
from ..powers.spore_cloud import POWER as SPORE_CLOUD


PATTERNS = (("21S", False), ("S21", False), ("s2!", True))


def make_fungi_beast(pattern: str, *, summoned: bool = False) -> EnemyDefinition:
    if (pattern, summoned) not in PATTERNS:
        raise ValueError("unsupported Fungi Beast encounter variant")
    growth = 1 if summoned else 2
    choices = {
        "2": ("bite", (Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),)),
        "1": ("power_up", (
            Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_PLAYERS),
            Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
        )),
        "!": ("power_up", (
            Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
            Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
        )),
        "S": ("grow", (Effect(EffectType.GAIN_STRENGTH, growth, Target.ENEMY),)),
        "s": ("grow", (Effect(EffectType.GAIN_STRENGTH, growth, Target.ENEMY),)),
    }
    moves = tuple(EnemyMove(choices[code][0], (index * 2 + 1, index * 2 + 2),
                            choices[code][1]) for index, code in enumerate(pattern))
    return EnemyDefinition(f"BGFungiBeast_{pattern}", hp=6 if summoned else 5,
                           attack=0, moves=moves, prebattle_effects=(
                               Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                                      power=SPORE_CLOUD),
                           ))


VARIANTS = tuple(make_fungi_beast(pattern, summoned=summoned)
                 for pattern, summoned in PATTERNS)
ENEMY = VARIANTS[0]
