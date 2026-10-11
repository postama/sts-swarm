"""Spiker's paired die patterns; source: monsters/bgbeyond/BGSpiker.java."""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target
from ..powers.spiker import POWER as SPIKER


PATTERNS = ("2T", "T2")


def make_spiker(pattern: str) -> EnemyDefinition:
    if pattern not in PATTERNS:
        raise ValueError("invalid Spiker encounter pattern")
    moves_by_symbol = {
        "2": ("attack_2", (Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),)),
        "T": ("gain_thorns", (Effect(EffectType.APPLY_POWER, 1,
                                    Target.ENEMY, power=SPIKER),)),
    }
    moves = tuple(EnemyMove(moves_by_symbol[symbol][0], rolls,
                            moves_by_symbol[symbol][1])
                  for symbol, rolls in zip(pattern, ((1, 2, 3), (4, 5, 6))))
    return EnemyDefinition(f"BGSpiker_{pattern}", hp=10, attack=0, moves=moves,
                           prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                     Target.ENEMY, power=SPIKER),))


VARIANTS = tuple(make_spiker(pattern) for pattern in PATTERNS)
ENEMY = VARIANTS[0]
