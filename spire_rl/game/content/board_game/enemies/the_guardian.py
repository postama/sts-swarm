"""The Guardian; source: monsters/bgexordium/BGTheGuardian.java.

The source switches to Close Up when damage breaks its Block while Mode Shift
is present. Its older HP-damage threshold code is commented out.
"""

from ....definitions import (DamageKind, Effect, EffectType, EnemyDefinition,
                             PowerDefinition, Resource, ScriptedEnemyMove, Target,
                             Trigger, TriggeredEffect)
from ..powers.mode_shift import POWER as MODE_SHIFT


# BGTheGuardian applies the base game's SharpHidePower with one damage.
_SHARP_HIDE = PowerDefinition("Sharp Hide", (), (
    TriggeredEffect(Trigger.PLAYER_NORMAL_ATTACK, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER,
               damage_kind=DamageKind.THORNS),
    ), requires_living_enemy=True),
), max_stacks=1)


def make_the_guardian(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    late = ascension >= 10
    return EnemyDefinition(
        f"BGTheGuardian{'_a10' if late else ''}", hp=40, attack=0,
        prebattle_effects=(Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                                  power=MODE_SHIFT),),
        scripted_moves=(
            ScriptedEnemyMove("whirlwind_charge", (
                Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_PLAYERS),
                Effect(EffectType.GAIN_BLOCK, 0, Target.ENEMY,
                       scaling_resource=Resource.PLAYERS_IN_COMBAT,
                       bonus_per_resource_unit=6 if late else 5),
            ), next_move_index=1),
            ScriptedEnemyMove("fierce_bash", (
                Effect(EffectType.DEAL_DAMAGE, 7 if late else 6,
                       Target.ALL_PLAYERS),
            ), next_move_index=0),
            ScriptedEnemyMove("close_up", (
                Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                       power=_SHARP_HIDE),
            ), next_move_index=3),
            ScriptedEnemyMove("roll_attack", (
                Effect(EffectType.DEAL_DAMAGE, 3 if late else 2,
                       Target.ALL_PLAYERS),
            ), next_move_index=4),
            ScriptedEnemyMove("twin_smash", (
                Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                       power=MODE_SHIFT),
                Effect(EffectType.CLEAR_BLOCK, 0, Target.ENEMY),
                Effect(EffectType.DEAL_DAMAGE, 4, Target.ALL_PLAYERS),
                Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
                Effect(EffectType.REMOVE_POWER, 0, Target.ENEMY,
                       power=_SHARP_HIDE),
            ), next_move_index=0),
        ),
        on_block_broken_required_power=MODE_SHIFT,
        on_block_broken_effects=(Effect(EffectType.REMOVE_POWER, 0,
                                        Target.ENEMY, power=MODE_SHIFT),),
        on_block_broken_next_move_index=2,
    )


VARIANTS = tuple(make_the_guardian(ascension) for ascension in (0, 10))
ENEMY = VARIANTS[0]
