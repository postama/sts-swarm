"""Time Eater's cycle and Haste; source: monsters/bgbeyond/BGTimeEater.java.

The bestiary marks both attacks as area damage and adds Dazed to head slam
only from Ascension 10. The pinned mod adds Dazed at every level.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..cards.dazed import CARD as DAZED
from ..cards.slimed import CARD as SLIMED
from ..powers.time_warp import POWER as TIME_WARP
from ..powers.time_eater_phase2_warning import POWER as PHASE_WARNING


def make_time_eater(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    hard = ascension >= 10
    reverb = 3 if hard else 2
    return EnemyDefinition(
        f"BGTimeEater{'_a10' if hard else ''}", 64 if hard else 60, 0,
        prebattle_effects=(
            Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=PHASE_WARNING),
            Effect(EffectType.APPLY_POWER, 5, Target.ALL_PLAYERS, power=TIME_WARP),
        ),
        scripted_moves=(
            ScriptedEnemyMove("reverberate", (
                Effect(EffectType.DEAL_DAMAGE, reverb, Target.ALL_PLAYERS),
                Effect(EffectType.DEAL_DAMAGE, reverb, Target.ALL_PLAYERS),
                Effect(EffectType.APPLY_POWER, 4, Target.ALL_PLAYERS,
                       power=TIME_WARP),
            )),
            ScriptedEnemyMove("ripple", (
                Effect(EffectType.ADD_TO_DISCARD, 3, Target.PLAYER, card=SLIMED),
                Effect(EffectType.APPLY_POWER, 3, Target.ALL_PLAYERS,
                       power=TIME_WARP),
            )),
            ScriptedEnemyMove("head_slam", (
                Effect(EffectType.DEAL_DAMAGE, 6, Target.ALL_PLAYERS),
                *((Effect(EffectType.ADD_TO_DRAW_TOP, 1,
                          Target.ALL_PLAYERS, card=DAZED),) if hard else ()),
                Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
                Effect(EffectType.APPLY_POWER, 5, Target.ALL_PLAYERS,
                       power=TIME_WARP),
            )),
        ), scripted_loop_start=0,
        on_first_defeat_effects=(
            Effect(EffectType.HEAL, 32 if hard else 30, Target.ENEMY),
            Effect(EffectType.REMOVE_POWER, 0, Target.ENEMY,
                   power=PHASE_WARNING),
            Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
            Effect(EffectType.CLEAR_WEAK, 0, Target.ENEMY),
            Effect(EffectType.CLEAR_VULNERABLE, 0, Target.ENEMY),
        ),
    )


VARIANTS = tuple(make_time_eater(ascension) for ascension in (0, 10))
ENEMY = VARIANTS[0]
