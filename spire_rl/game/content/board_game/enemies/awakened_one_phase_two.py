"""Awakened One: Phase 2; source: monsters/bgbeyond/BGAwakenedOne.java
and Bestiary-Monsters.json BGAwakenedOne2.

The separate card is revealed only after Phase 1 dies. Its Ascension 10
Rebirth counts Powers still in play when this phase is summoned.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition, Resource,
                             ScriptedEnemyMove, Target)
from ..cards.void_card import CARD as VOID


def make_awakened_one_phase_two(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    late = ascension >= 10
    return EnemyDefinition(
        f"BGAwakenedOne2{'_a10' if late else ''}", hp=50, attack=0,
        prebattle_effects=(Effect(
            EffectType.GAIN_STRENGTH, 0, Target.ENEMY,
            scaling_resource=Resource.PLAYER_POWERS_IN_PLAY,
            bonus_per_resource_unit=1, ignore_strength_cap=True),) if late else (),
        scripted_moves=(
            ScriptedEnemyMove("dark_echo", (
                Effect(EffectType.DEAL_DAMAGE, 6 if late else 7,
                       Target.ALL_PLAYERS),
            )),
            ScriptedEnemyMove("sludge", (
                Effect(EffectType.DEAL_DAMAGE, 4, Target.ALL_PLAYERS),
                Effect(EffectType.ADD_TO_DISCARD, 2, Target.ALL_PLAYERS,
                       card=VOID),
            )),
            ScriptedEnemyMove("double_tackle", (
                Effect(EffectType.DEAL_DAMAGE, 3, Target.ALL_PLAYERS),
                Effect(EffectType.DEAL_DAMAGE, 3, Target.ALL_PLAYERS),
                Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
            )),
        ), scripted_loop_start=0,
    )


VARIANTS = tuple(make_awakened_one_phase_two(ascension) for ascension in (0, 10))
ENEMY = VARIANTS[0]
