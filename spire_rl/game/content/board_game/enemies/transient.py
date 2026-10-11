"""Transient's escalating attacks and Fading; Source: monsters/bgbeyond/BGTransient.java."""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             PowerDefinition, ScriptedEnemyMove, Target)
from ..powers.shifting import POWER as SHIFTING


FADING = PowerDefinition("Fading", (), defeat_enemy_when_stacks_expire=True)

ENEMY = EnemyDefinition(
    "BGTransient", hp=99, attack=0,
    prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 4, Target.ENEMY, power=FADING),
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=SHIFTING),
    ),
    scripted_moves=tuple(
        ScriptedEnemyMove(f"attack_{damage}", (
            Effect(EffectType.DEAL_DAMAGE, damage, Target.PLAYER),
        )) for damage in (6, 9, 12, 15)
    ),
)
