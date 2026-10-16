"""Awakened One; source: monsters/bgbeyond/BGAwakenedOne.java.

The first lethal hit clears its powers and queues a rebirth turn at zero HP.
At ascension ten, rebirth gains Strength from Power cards played this combat.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             PowerDefinition, Resource, ScriptedEnemyMove,
                             Target)
from ..cards.void_card import CARD as VOID
from ..powers.curiosity import POWER as CURIOSITY


_UNAWAKENED = PowerDefinition("Unawakened", (), max_stacks=1,
                              marks_first_defeat_revival=True)


def make_awakened_one(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    late = ascension >= 10
    rebirth_effects = [Effect(EffectType.HEAL, 50, Target.ENEMY)]
    if late:
        rebirth_effects.append(Effect(
            EffectType.GAIN_STRENGTH, 0, Target.ENEMY,
            scaling_resource=Resource.POWERS_PLAYED_THIS_COMBAT,
            bonus_per_resource_unit=1, ignore_strength_cap=True))
    return EnemyDefinition(
        f"BGAwakenedOne{'_a10' if late else ''}", hp=50, attack=0,
        prebattle_effects=(
            Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=CURIOSITY),
            Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=_UNAWAKENED),
        ),
        scripted_moves=(
            ScriptedEnemyMove("slash", (
                Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
            ), next_move_index=1),
            ScriptedEnemyMove("soul_strike", (
                Effect(EffectType.DEAL_DAMAGE, 6 if late else 5,
                       Target.PLAYER),
            ), next_move_index=2),
            ScriptedEnemyMove("double_strike", (
                Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
                Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
            ), next_move_index=0),
            ScriptedEnemyMove("dark_echo", (
                Effect(EffectType.DEAL_DAMAGE, 6 if late else 7,
                       Target.PLAYER),
            ), next_move_index=4),
            ScriptedEnemyMove("sludge", (
                Effect(EffectType.DEAL_DAMAGE, 4, Target.PLAYER),
                Effect(EffectType.ADD_TO_DISCARD, 2, Target.PLAYER,
                       card=VOID),
            ), next_move_index=5),
            ScriptedEnemyMove("double_tackle", (
                Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
                Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
                Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
            ), next_move_index=3),
        ),
        on_lethal_effects=(Effect(EffectType.CLEAR_ALL_ENEMY_POWERS, 0,
                                  Target.ENEMY),),
        on_lethal_move=ScriptedEnemyMove("rebirth", tuple(rebirth_effects),
                                        next_move_index=3),
    )


VARIANTS = tuple(make_awakened_one(ascension) for ascension in (0, 10))
ENEMY = VARIANTS[0]
