"""Exploder; source: monsters/bgbeyond/BGExploder.java.

Its Explosive power displays a countdown, while the source's scripted move
sequence performs the final attack and self-destruction.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)


ENEMY = EnemyDefinition("BGExploder", hp=8, attack=0, scripted_moves=(
    ScriptedEnemyMove("attack", (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
    )),
    ScriptedEnemyMove("pause", ()),
    ScriptedEnemyMove("explode", (
        Effect(EffectType.DEAL_DAMAGE, 10, Target.PLAYER),
        Effect(EffectType.DEFEAT_SELF, 0, Target.ENEMY),
    )),
))
