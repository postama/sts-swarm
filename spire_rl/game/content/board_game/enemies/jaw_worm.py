"""Jaw Worm encounter variants; source: monsters/bgexordium/BGJawWorm.java.

BoardGame.java registers difficulty 0, 1, 3, and three difficulty-2 patterns.
Each behavior character controls one pair of die outcomes: Strength and Block,
attack with Block, or a larger attack.
"""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target

_BEHAVIORS = {0: "sda", 1: "DAs", 3: "dsa"}
_HARD_BEHAVIORS = ("SDA", "DAS", "ASD")


def make_jaw_worm(difficulty: int = 0, behavior: str = "") -> EnemyDefinition:
    if (difficulty not in (0, 1, 2, 3)
            or (difficulty == 2 and behavior not in _HARD_BEHAVIORS)
            or (difficulty != 2 and behavior)):
        raise ValueError("invalid Jaw Worm difficulty or behavior")
    pattern = behavior if difficulty == 2 else _BEHAVIORS[difficulty]
    hp = 8 if difficulty == 0 else 7 if difficulty == 3 else 10
    chomp = 3 if difficulty in (0, 3) else 4
    thrash = 2 if difficulty in (0, 3) else 3
    bellow_block = 3 if difficulty == 2 else 2
    choices = {
        "S": ("bellow", (
            Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
            Effect(EffectType.GAIN_BLOCK, bellow_block, Target.ENEMY),
        )),
        "D": ("thrash", (
            Effect(EffectType.DEAL_DAMAGE, thrash, Target.PLAYER),
            Effect(EffectType.GAIN_BLOCK, 1, Target.ENEMY),
        )),
        "A": ("chomp", (Effect(EffectType.DEAL_DAMAGE, chomp, Target.PLAYER),)),
    }
    moves = tuple(EnemyMove(choices[letter.upper()][0],
                            (2 * index + 1, 2 * index + 2),
                            choices[letter.upper()][1])
                  for index, letter in enumerate(pattern))
    key = "BGJawWorm" if difficulty == 0 else (
        f"BGJawWorm_d2_{behavior}" if difficulty == 2 else
        f"BGJawWorm_d{difficulty}")
    return EnemyDefinition(key, hp=hp, attack=0, moves=moves)


VARIANTS = (make_jaw_worm(), make_jaw_worm(1), make_jaw_worm(3),
            *(make_jaw_worm(2, behavior) for behavior in _HARD_BEHAVIORS))
ENEMY = VARIANTS[0]
