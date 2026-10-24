"""The Champ; source: monsters/bgcity/BGChamp.java.

The first lethal hit restores 40 HP and immediately declares Anger
as the next intent. The first phase's stance grants three Block after attacking.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             Resource, ScriptedEnemyMove, Target)
from ..powers.champ_phase2_warning import POWER as PHASE_WARNING


def make_champ(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    late = ascension >= 10
    hp = 45 if late else 40
    return EnemyDefinition(
        f"BGChamp{'_a10' if late else ''}", hp=hp, attack=0,
        prebattle_effects=(Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                                  power=PHASE_WARNING),),
        scripted_moves=(
            ScriptedEnemyMove("heavy_slash", (
                Effect(EffectType.DEAL_DAMAGE, 4, Target.ALL_PLAYERS),
            ), next_move_index=1),
            ScriptedEnemyMove("face_slap", (
                Effect(EffectType.APPLY_WEAK, 1, Target.ALL_PLAYERS),
                Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
            ), next_move_index=2),
            ScriptedEnemyMove("defensive_stance", (
                Effect(EffectType.DEAL_DAMAGE, 6 if late else 5,
                       Target.ALL_PLAYERS),
                Effect(EffectType.GAIN_BLOCK, 3, Target.ENEMY),
            ), next_move_index=0),
            ScriptedEnemyMove("anger", (
                Effect(EffectType.CLEAR_WEAK, 0, Target.ENEMY),
                Effect(EffectType.CLEAR_VULNERABLE, 0, Target.ENEMY),
            ), next_move_index=4),
            ScriptedEnemyMove("execute", (
                Effect(EffectType.DEAL_DAMAGE, 4, Target.ALL_PLAYERS),
                Effect(EffectType.DEAL_DAMAGE, 4, Target.ALL_PLAYERS),
            ), next_move_index=5),
            ScriptedEnemyMove("gloat", (
                Effect(EffectType.GAIN_STRENGTH, 2 if late else 1,
                       Target.ENEMY),
            ), next_move_index=4),
        ),
        on_first_defeat_effects=(
            Effect(EffectType.HEAL, 0, Target.ENEMY,
                   scaling_resource=Resource.PLAYERS_IN_COMBAT,
                   bonus_per_resource_unit=40),
            Effect(EffectType.REMOVE_POWER, 0, Target.ENEMY,
                   power=PHASE_WARNING),
        ), on_first_defeat_next_move_index=3,
    )


VARIANTS = tuple(make_champ(ascension) for ascension in (0, 10))
ENEMY = VARIANTS[0]
