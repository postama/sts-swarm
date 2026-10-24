"""Bronze Automaton; source: monsters/bgcity/BGBronzeAutomaton.java.

It opens with one Bronze Orb from BGTheCity.java's variant pool.
The bestiary marks both attacks as area damage. The pinned mod damages only
its local player.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from .bronze_orb import VARIANTS as BRONZE_ORB_VARIANTS


def make_bronze_automaton(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    late = ascension >= 10
    boost = (Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),)
    cleanse = (Effect(EffectType.CLEAR_WEAK, 0, Target.ENEMY),
               Effect(EffectType.CLEAR_VULNERABLE, 0, Target.ENEMY))
    return EnemyDefinition(
        f"BGBronzeAutomaton{'_a10' if late else ''}", hp=60 if late else 55,
        attack=0,
        prebattle_effects=(Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF,
                                  enemy_options=BRONZE_ORB_VARIANTS,
                                  summon_pool="bronze_orb"),),
        scripted_moves=(
            ScriptedEnemyMove("boost", boost + (cleanse if late else ())),
            ScriptedEnemyMove("flail", (
                Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_PLAYERS),
                Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_PLAYERS),
            )),
            ScriptedEnemyMove("boost_cleanse", boost + cleanse),
            ScriptedEnemyMove("hyper_beam", (
                Effect(EffectType.DEAL_DAMAGE, 9 if late else 7,
                       Target.ALL_PLAYERS),
            )),
        ), scripted_loop_start=0,
    )


VARIANTS = tuple(make_bronze_automaton(ascension) for ascension in (0, 10))
ENEMY = VARIANTS[0]
