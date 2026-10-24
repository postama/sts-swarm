"""Fat Gremlin; source: monsters/bgexordium/BGGremlinFat.java.

The bestiary marks its repeated attack as area damage. The pinned mod damages
only its one local player.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)

ENEMY = EnemyDefinition("BGGremlinFat", hp=3, attack=1, scripted_moves=(
    ScriptedEnemyMove("attack", (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_PLAYERS),
    )),
), scripted_loop_start=0)
