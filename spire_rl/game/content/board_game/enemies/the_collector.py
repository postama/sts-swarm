"""The Collector; source: monsters/bgcity/BGTheCollector.java."""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)
from ..cards.burn import CARD as BURN
from ..cards.dazed import CARD as DAZED
from .torch_head import ENEMY as TORCH_HEAD


_SUMMON = (Effect(EffectType.SUMMON_ENEMY, 2, Target.SELF,
                  enemy_options=(TORCH_HEAD, TORCH_HEAD),
                  summon_slot_group="collector_torch_heads"),)
_FIREBALL = (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ALL_PLAYERS),
    Effect(EffectType.GAIN_STRENGTH, 1, Target.ALL_ENEMIES),
)


def make_the_collector(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    late = ascension >= 10
    rake = (Effect(EffectType.DEAL_DAMAGE, 6 if late else 5,
                   Target.ALL_PLAYERS),)
    debuff = (
        Effect(EffectType.APPLY_WEAK, 2, Target.PLAYER),
        Effect(EffectType.ADD_TO_DRAW_TOP, 2, Target.PLAYER, card=DAZED),
        Effect(EffectType.ADD_TO_DISCARD, 3 if late else 2,
               Target.PLAYER, card=BURN),
    )
    return EnemyDefinition(
        f"BGTheCollector{'_a10' if late else ''}",
        hp=60 if late else 57, attack=0,
        scripted_moves=(
            ScriptedEnemyMove("summon", _SUMMON),
            ScriptedEnemyMove("fireball_buff", _FIREBALL),
            ScriptedEnemyMove("rake", rake),
            ScriptedEnemyMove("mega_debuff", debuff),
            ScriptedEnemyMove("summon_again", _SUMMON),
            ScriptedEnemyMove("fireball_buff_again", _FIREBALL),
            ScriptedEnemyMove("rake_again", rake),
        ), scripted_loop_start=4,
    )


VARIANTS = tuple(make_the_collector(ascension) for ascension in (0, 10))
ENEMY = VARIANTS[0]
