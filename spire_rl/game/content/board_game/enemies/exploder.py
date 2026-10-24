"""Exploder; source: monsters/bgbeyond/BGExploder.java.

Its Explosive power counts down, while the source's scripted move sequence
performs the final attack and self-destruction. The bestiary marks the final
blast as an area attack; the pinned mod damages only its one local player.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..powers.explosive import POWER as EXPLOSIVE


ENEMY = EnemyDefinition("BGExploder", hp=8, attack=0,
                        prebattle_effects=(
                            Effect(EffectType.APPLY_POWER, 3, Target.ENEMY,
                                   power=EXPLOSIVE),
                        ), scripted_moves=(
    ScriptedEnemyMove("attack", (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
    )),
    ScriptedEnemyMove("pause", ()),
    ScriptedEnemyMove("explode", (
        Effect(EffectType.DEAL_DAMAGE, 10, Target.ALL_PLAYERS),
        Effect(EffectType.DEFEAT_SELF, 0, Target.ENEMY),
    )),
))
