"""Gremlin Wizard; source: monsters/bgexordium/BGGremlinWizard.java."""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)


ENEMY = EnemyDefinition("BGGremlinWizard", hp=4, attack=0, scripted_moves=(
    ScriptedEnemyMove("charge", ()),
    ScriptedEnemyMove("magic_blast", (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
    )),
))
