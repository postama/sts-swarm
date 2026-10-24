"""Healer encounter patterns; source: monsters/bgcity/BGHealer.java.

BGTheCity.java supplies H2S and 2SH. Healer's death reaction is represented
by the surviving Centurion definition.
The bestiary marks the Strength-to-all move as acting last.
"""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target


PATTERNS = ("H2S", "2SH")


def make_healer(pattern: str) -> EnemyDefinition:
    if pattern not in PATTERNS:
        raise ValueError("unsupported Healer encounter pattern")
    choices = {
        "2": ("attack_weak", (
            Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
            Effect(EffectType.APPLY_WEAK, 1, Target.PLAYER),
        )),
        "H": ("heal_all", (Effect(EffectType.HEAL, 3, Target.ALL_ENEMIES),)),
        "S": ("strength_all", (Effect(EffectType.GAIN_STRENGTH, 1,
                                         Target.ALL_ENEMIES),)),
    }
    moves = tuple(EnemyMove(choices[code][0], (index * 2 + 1,
                                                index * 2 + 2), choices[code][1],
                            acts_last=(code == "S"))
                  for index, code in enumerate(pattern))
    return EnemyDefinition(f"BGHealer_{pattern}", hp=12, attack=0, moves=moves)


VARIANTS = tuple(make_healer(pattern) for pattern in PATTERNS)
ENEMY = VARIANTS[0]
