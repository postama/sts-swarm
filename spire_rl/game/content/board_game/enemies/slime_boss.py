"""Slime Boss; source: monsters/bgexordium/BGSlimeBoss.java and bestiary.

Its lethal hit queues a split into one hard Large Acid Slime, one Medium Acid
Slime, and one Medium Spike Slime. Variant pools are defined in BGExordium.java.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..cards.slimed import CARD as SLIMED
from .acid_slime_large import make_large_acid_slime
from .acid_slime_medium import VARIANTS as ACID_MEDIUM_VARIANTS
from .spike_slime_medium import VARIANTS as SPIKE_MEDIUM_VARIANTS


def make_slime_boss(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    late = ascension >= 10
    large_options = tuple(make_large_acid_slime(
        hard=True, pattern=pattern, ascension=ascension)
        for pattern in ("4SW", "SW4", "W4S", "W4S"))
    split = ScriptedEnemyMove("split", (
        Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF,
               enemy_options=large_options, summon_pool="large_acid_slime",
               on_summon_effects=(
                   Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
               ) if late else ()),
        Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF,
               enemy_options=ACID_MEDIUM_VARIANTS,
               summon_pool="acid_slime_medium"),
        Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF,
               enemy_options=SPIKE_MEDIUM_VARIANTS,
               summon_pool="spike_slime_medium"),
        Effect(EffectType.DEFEAT_SELF, 0, Target.ENEMY),
    ))
    return EnemyDefinition(
        f"BGSlimeBoss{'_a10' if late else ''}", hp=23 if late else 22,
        attack=0, scripted_moves=(
            ScriptedEnemyMove("sticky", (
                Effect(EffectType.ADD_TO_DISCARD, 4 if late else 3,
                       Target.ALL_PLAYERS, card=SLIMED),
            )),
            ScriptedEnemyMove("tackle", (
                Effect(EffectType.DEAL_DAMAGE, 3, Target.ALL_PLAYERS),
                Effect(EffectType.ADD_TO_DISCARD, 2, Target.ALL_PLAYERS,
                       card=SLIMED),
            )),
            ScriptedEnemyMove("slam", (
                Effect(EffectType.DEAL_DAMAGE, 6, Target.ALL_PLAYERS),
            )),
        ), scripted_loop_start=0, on_lethal_move=split,
    )


VARIANTS = tuple(make_slime_boss(ascension) for ascension in (0, 10))
ENEMY = VARIANTS[0]
