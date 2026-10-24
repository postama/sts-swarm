"""Nemesis scripted cycle; source: monsters/bgbeyond/BGNemesis.java.

The bestiary marks every hit and Burn insertion as area effects. The pinned
mod applies them only to its local player.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..cards.burn import CARD as BURN
from ..powers.intangible_enemy import POWER as INTANGIBLE


def make_nemesis(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    if ascension == 0:
        hp, first_hit, heavy_hit, burn_count, second_burn, fire_count = 30, 4, 7, 4, 1, 2
    elif ascension < 12:
        hp, first_hit, heavy_hit, burn_count, second_burn, fire_count = 35, 5, 8, 5, 1, 2
    else:
        hp, first_hit, heavy_hit, burn_count, second_burn, fire_count = 36, 6, 8, 5, 2, 3
    intangible = Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=INTANGIBLE)
    return EnemyDefinition(
        f"BGNemesis{'_a1' if 0 < ascension < 12 else '_a12' if ascension >= 12 else ''}",
        hp, 0,
        scripted_moves=(
            ScriptedEnemyMove("burn", (
                Effect(EffectType.ADD_TO_DISCARD, burn_count, Target.ALL_PLAYERS, card=BURN),
                intangible,
            )),
            ScriptedEnemyMove("slash", (
                Effect(EffectType.DEAL_DAMAGE, first_hit, Target.ALL_PLAYERS),
                intangible,
            )),
            ScriptedEnemyMove("fire", (
                *(Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_PLAYERS)
                  for _ in range(fire_count)),
                Effect(EffectType.ADD_TO_DISCARD, second_burn, Target.ALL_PLAYERS, card=BURN),
                intangible,
            )),
            ScriptedEnemyMove("scythe", (
                Effect(EffectType.DEAL_DAMAGE, heavy_hit, Target.ALL_PLAYERS),
                intangible,
            )),
        ), scripted_loop_start=2,
    )


VARIANTS = tuple(make_nemesis(ascension) for ascension in (0, 1, 12))
ENEMY = VARIANTS[0]
