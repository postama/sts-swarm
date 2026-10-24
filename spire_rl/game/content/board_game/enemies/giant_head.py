"""Giant Head ascension variants; source: monsters/bgbeyond/BGGiantHead.java."""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..powers.slow import POWER as SLOW


def make_giant_head(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    if ascension >= 12:
        hp, secondary, smash, suffix = 90, 6, 9, "_a12"
    elif ascension >= 1:
        hp, secondary, smash, suffix = 85, 5, 8, "_a1"
    else:
        hp, secondary, smash, suffix = 80, 0, 7, ""
    opening = ((Effect(EffectType.DEAL_DAMAGE, secondary, Target.ALL_PLAYERS),)
               if secondary else ())
    return EnemyDefinition(
        f"BGGiantHead{suffix}", hp, 0,
        prebattle_effects=(Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                                  power=SLOW),),
        scripted_moves=(
            ScriptedEnemyMove("count_3", ()),
            ScriptedEnemyMove("count_2", opening),
            ScriptedEnemyMove("count_1", ()),
            ScriptedEnemyMove("it_is_time", (
                Effect(EffectType.DEAL_DAMAGE, smash, Target.ALL_PLAYERS),
                Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
            )),
        ),
        scripted_loop_start=3,
    )


VARIANTS = tuple(make_giant_head(ascension) for ascension in (0, 1, 12))
ENEMY = VARIANTS[0]
