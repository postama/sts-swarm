"""Repulsor encounter patterns; source: monsters/bgbeyond/BGRepulsor.java."""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target
from ..cards.dazed import CARD as DAZED


PATTERNS = ("3D", "D3")


def make_repulsor(pattern: str) -> EnemyDefinition:
    if pattern not in PATTERNS:
        raise ValueError("invalid Repulsor encounter pattern")
    effects = {
        "3": ("attack_3", (Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),)),
        "D": ("daze_attack", (
            Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
            Effect(EffectType.ADD_TO_DRAW_TOP, 2, Target.PLAYER, card=DAZED),
        )),
    }
    moves = tuple(EnemyMove(effects[code][0], rolls, effects[code][1])
                  for code, rolls in zip(pattern, ((1, 2, 3), (4, 5, 6))))
    return EnemyDefinition(f"BGRepulsor_{pattern}", hp=7, attack=0, moves=moves)


VARIANTS = tuple(make_repulsor(pattern) for pattern in PATTERNS)
ENEMY = VARIANTS[0]
