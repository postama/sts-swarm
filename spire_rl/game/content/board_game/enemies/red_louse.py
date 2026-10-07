"""Red Louse encounter variants; source: monsters/bgexordium/BGRedLouse.java.

BoardGame.java instantiates easy S21, hard S22, and easy 21S variants.
"""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target
from ..powers.curl_up import POWER as CURL_UP


def _red_louse(key: str, hp: int, pattern: str) -> EnemyDefinition:
    choices = {
        "S": ("strengthen", (Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),)),
        "1": ("bite_1", (Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),)),
        "2": ("bite_2", (Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),)),
    }
    moves = tuple(EnemyMove(choices[code][0], (2 * index + 1, 2 * index + 2),
                            choices[code][1]) for index, code in enumerate(pattern))
    return EnemyDefinition(key, hp, 0, moves=moves, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=CURL_UP),))


ENEMY = _red_louse("BGRedLouse_S21", 3, "S21")
HARD_S22 = _red_louse("BGRedLouse_hard_S22", 4, "S22")
EASY_21S = _red_louse("BGRedLouse_21S", 3, "21S")
VARIANTS = (ENEMY, HARD_S22, EASY_21S)
