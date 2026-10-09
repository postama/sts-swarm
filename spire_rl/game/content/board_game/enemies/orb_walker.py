"""Orb Walker patterns; source: monsters/bgbeyond/BGOrbWalker.java.

BoardGame.java registers the 23 and 32 encounter variants.
"""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target
from ..cards.dazed import CARD as DAZED
from ..powers.orb_walker import POWER as ORB_WALKER_POWER


PATTERNS = ("23", "32")


def make_orb_walker(pattern: str) -> EnemyDefinition:
    if pattern not in PATTERNS:
        raise ValueError("invalid Orb Walker encounter pattern")
    choices = {
        "2": ("claw_strength", (
            Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
            Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
        )),
        "3": ("laser_dazed", (
            Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
            Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.PLAYER, card=DAZED),
        )),
    }
    moves = tuple(EnemyMove(choices[code][0], (3 * index + 1,
                                                3 * index + 2,
                                                3 * index + 3),
                            choices[code][1]) for index, code in enumerate(pattern))
    return EnemyDefinition(f"BGOrb Walker_{pattern}", hp=22, attack=0,
                           moves=moves, prebattle_effects=(
                               Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                                      power=ORB_WALKER_POWER),
                           ))


VARIANTS = tuple(make_orb_walker(pattern) for pattern in PATTERNS)
ENEMY = VARIANTS[0]
