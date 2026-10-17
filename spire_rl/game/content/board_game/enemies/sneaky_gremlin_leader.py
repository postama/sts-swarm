"""Sneaky team leader; source: monsters/bgexordium/BGGremlinSneaky.java.

Its prebattle action summons two Gremlins via BGSpawnTwoGremlinsAction.java.
"""

from ....definitions import Effect, EffectType, EnemyDefinition, Target
from .angry_gremlin import TEAM_OPTIONS


ENEMY = EnemyDefinition(
    "BGGremlinSneaky_leader", hp=2, attack=2,
    prebattle_effects=(Effect(
        EffectType.SUMMON_ENEMY, 2, Target.SELF,
        enemy_options=TEAM_OPTIONS, summon_pool="gremlin_team",
    ),),
)
