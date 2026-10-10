"""Snake Dagger; source: monsters/bgbeyond/BGSnakeDagger.java."""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)


ENEMY = EnemyDefinition("BGSnakeDagger", hp=5, attack=0, scripted_moves=(
    ScriptedEnemyMove("slash", (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
    )),
    ScriptedEnemyMove("suicide_strike", (
        Effect(EffectType.DEAL_DAMAGE, 5, Target.PLAYER),
        Effect(EffectType.DEFEAT_SELF, 0, Target.ENEMY),
    )),
))
