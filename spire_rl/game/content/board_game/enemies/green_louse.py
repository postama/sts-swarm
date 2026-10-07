"""Green Louse summon variants; source: monsters/bgexordium/BGGreenLouse.java.

BGExordium.getSummonGreenLouse selects 1W2 or 21W without replacement.
"""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target
from ..powers.curl_up import POWER as CURL_UP


def _green_louse(key: str, pattern: str) -> EnemyDefinition:
    choices = {
        "W": ("weaken", (Effect(EffectType.APPLY_WEAK, 1, Target.PLAYER),)),
        "1": ("bite_1", (Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),)),
        "2": ("bite_2", (Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),)),
    }
    moves = tuple(EnemyMove(choices[code][0], (2 * index + 1, 2 * index + 2),
                            choices[code][1]) for index, code in enumerate(pattern))
    return EnemyDefinition(key, 3, 0, moves=moves, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=CURL_UP),))


ENEMY = _green_louse("BGGreenLouse_1W2", "1W2")
ALT_21W = _green_louse("BGGreenLouse_21W", "21W")
VARIANTS = (ENEMY, ALT_21W)
