"""Byrd die patterns; Source: monsters/bgcity/BGByrd.java."""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target
from ..powers.flight import POWER as FLIGHT


PATTERNS = ("S13", "S31", "31S")


def make_byrd(pattern: str, *, hp: int = 4) -> EnemyDefinition:
    if (pattern, hp) not in ({(item, 4) for item in PATTERNS} | {("1S3", 5)}):
        raise ValueError("invalid Byrd encounter pattern or HP")
    peck = (Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),) * 2
    moves_by_symbol = {
        "1": ("peck_twice", peck),
        "3": ("swoop", (Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),)),
        "S": ("caw", (Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),)),
    }
    moves = tuple(EnemyMove(moves_by_symbol[symbol][0], rolls,
                            moves_by_symbol[symbol][1])
                  for symbol, rolls in zip(pattern, ((1, 2), (3, 4), (5, 6))))
    return EnemyDefinition(f"BGByrd_{pattern}_{hp}", hp=hp, attack=0, moves=moves,
                           prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                     Target.ENEMY, power=FLIGHT),))


VARIANTS = (*tuple(make_byrd(pattern) for pattern in PATTERNS),
            make_byrd("1S3", hp=5))
ENEMY = VARIANTS[0]
