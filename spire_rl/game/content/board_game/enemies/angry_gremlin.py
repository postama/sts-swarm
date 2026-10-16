"""Angry Gremlin; source: monsters/bgexordium/BGGremlinAngry.java.

BoardGame.java uses the leader form for Angry Gremlin Team. The source imports
the base game's Angry power, which responds to attack HP loss.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             PowerDefinition, Target, Trigger, TriggeredEffect)
from .fat_gremlin import ENEMY as FAT_GREMLIN
from .gremlin_wizard import ENEMY as GREMLIN_WIZARD
from .sneaky_gremlin import ENEMY as SNEAKY_GREMLIN


ANGRY = PowerDefinition("Angry", (), (
    TriggeredEffect(Trigger.ENEMY_ATTACK_HP_LOST, 1.0, (
        Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
    )),
), max_stacks=1)

MINION = EnemyDefinition("BGGremlinAngry", hp=4, attack=1,
                         prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                   Target.ENEMY, power=ANGRY),))
_TEAM_OPTIONS = (MINION, MINION, SNEAKY_GREMLIN, SNEAKY_GREMLIN,
                 FAT_GREMLIN, FAT_GREMLIN, GREMLIN_WIZARD, GREMLIN_WIZARD)
LEADER = EnemyDefinition("BGGremlinAngry_leader", hp=4, attack=1,
                         prebattle_effects=(
                             Effect(EffectType.SUMMON_ENEMY, 2, Target.SELF,
                                    enemy_options=_TEAM_OPTIONS,
                                    summon_pool="gremlin_team"),
                             Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                                    power=ANGRY),
                         ))

VARIANTS = (MINION, LEADER)
ENEMY = MINION
