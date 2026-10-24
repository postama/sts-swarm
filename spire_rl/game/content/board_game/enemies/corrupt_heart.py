"""Corrupt Heart's opening and repeating cycle; source:
monsters/bgending/BGCorruptHeart.java and Bestiary-Monsters.json.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..cards.burn import CARD as BURN
from ..cards.slimed import CARD as SLIMED
from ..powers.beat_of_death import HARD_POWER as HARD_BEAT_OF_DEATH
from ..powers.beat_of_death import POWER as BEAT_OF_DEATH
from ..powers.invincible_enemy import POWER as INVINCIBLE


def make_corrupt_heart(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    hard = ascension >= 11
    beat = HARD_BEAT_OF_DEATH if hard else BEAT_OF_DEATH
    status = BURN if hard else SLIMED
    return EnemyDefinition(
        f"BGCorruptHeart{'_a11' if hard else ''}", 120 if hard else 100, 0,
        prebattle_effects=(
            Effect(EffectType.APPLY_POWER, 60 if hard else 50, Target.ENEMY,
                   power=INVINCIBLE),
            Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=beat),
        ),
        scripted_moves=(
            ScriptedEnemyMove("debilitate", (
                Effect(EffectType.APPLY_WEAK, 1, Target.ALL_PLAYERS),
                Effect(EffectType.APPLY_VULNERABLE, 1, Target.ALL_PLAYERS),
                Effect(EffectType.ADD_TO_DRAW_TOP, 5, Target.ALL_PLAYERS,
                       card=status),
                Effect(EffectType.SHUFFLE_DRAW_PILE, 0, Target.SELF),
            )),
            ScriptedEnemyMove("echo_attack", (
                Effect(EffectType.DEAL_DAMAGE, 5, Target.ALL_PLAYERS),
            )),
            ScriptedEnemyMove("blood_shots", (
                Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_PLAYERS),
                Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_PLAYERS),
            )),
            ScriptedEnemyMove("buff", (
                Effect(EffectType.GAIN_STRENGTH, 2, Target.ENEMY),
                Effect(EffectType.APPLY_POWER, 2 if hard else 1, Target.ENEMY,
                       power=beat),
                Effect(EffectType.REMOVE_POWER, 0, Target.ENEMY,
                       power=INVINCIBLE),
            )),
        ), scripted_loop_start=1,
    )


VARIANTS = tuple(make_corrupt_heart(ascension) for ascension in (0, 11))
ENEMY = VARIANTS[0]
