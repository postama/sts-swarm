"""Large Acid Slime; source: monsters/bgexordium/BGAcidSlime_L.java.

BoardGame.java uses the non-hard repeating sequence. BGSlimeBoss.java summons
the hard form, whose patterns come from BGExordium.java.
The bestiary marks only the non-hard opening splash as area damage. The pinned
mod applies that move to its one local player.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition, EnemyMove,
                             ScriptedEnemyMove, Target)
from ..cards.dazed import CARD as DAZED
from ..cards.slimed import CARD as SLIMED
from .acid_slime_medium import VARIANTS as MEDIUM_VARIANTS


HARD_PATTERNS = ("4SW", "SW4", "W4S")
_SUMMON = Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF,
                 enemy_options=MEDIUM_VARIANTS,
                 summon_pool="acid_slime_medium", max_living_summons=4)


def make_large_acid_slime(*, hard: bool = False, pattern: str | None = None,
                          ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    if hard:
        if pattern not in HARD_PATTERNS:
            raise ValueError("unsupported hard Large Acid Slime pattern")
        choices = {
            "4": ("tackle_4", (Effect(EffectType.DEAL_DAMAGE, 4, Target.PLAYER),)),
            "S": ("slimed_tackle", (
                Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
                Effect(EffectType.ADD_TO_DISCARD, 2, Target.PLAYER, card=SLIMED),
            )),
            "W": ("weak_lick", (
                Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
                Effect(EffectType.APPLY_WEAK, 2, Target.PLAYER),
            )),
        }
        moves = tuple(EnemyMove(choices[code][0], (index * 2 + 1,
                                                    index * 2 + 2), choices[code][1])
                      for index, code in enumerate(pattern))
        suffix = "_a10" if ascension >= 10 else ""
        return EnemyDefinition(
            f"BGAcidSlime_L_hard_{pattern}{suffix}", hp=12, attack=0,
            moves=moves,
            prebattle_effects=(Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),)
            if ascension >= 10 else (),
        )
    if pattern is not None:
        raise ValueError("non-hard Large Acid Slime has a fixed sequence")
    late = ascension >= 7
    return EnemyDefinition(
        f"BGAcidSlime_L{'_a7' if late else ''}", hp=9 if late else 8,
        attack=0, scripted_moves=(
            ScriptedEnemyMove("splash", (
                Effect(EffectType.DEAL_DAMAGE, 2 if late else 1,
                       Target.ALL_PLAYERS),
            )),
            ScriptedEnemyMove("dazed_tackle", (
                Effect(EffectType.DEAL_DAMAGE, 4, Target.PLAYER),
                Effect(EffectType.ADD_TO_DRAW_TOP, 2 if late else 1,
                       Target.PLAYER, card=DAZED),
            )),
            ScriptedEnemyMove("summon", (_SUMMON,)),
        ), scripted_loop_start=0,
    )


VARIANTS = (make_large_acid_slime(), make_large_acid_slime(ascension=7),
            *(make_large_acid_slime(hard=True, pattern=pattern, ascension=ascension)
              for pattern in HARD_PATTERNS for ascension in (0, 10)))
ENEMY = VARIANTS[0]
