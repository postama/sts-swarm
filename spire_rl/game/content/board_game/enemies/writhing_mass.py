"""Writhing Mass die table; source: monsters/bgbeyond/BGWrithingMass.java.

The bestiary marks die-one Vulnerable and die-two Dazed as area effects; die
one acts last. The pinned mod affects only its local player.
"""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target
from ..cards.dazed import CARD as DAZED
from ..powers.reactive import POWER as REACTIVE


ENEMY = EnemyDefinition("BGWrithingMass", 27, 0, moves=(
    EnemyMove("ominous_noise", (1,), (
        Effect(EffectType.APPLY_VULNERABLE, 1, Target.ALL_PLAYERS),
    ), acts_last=True),
    EnemyMove("dazed", (2,), (
        Effect(EffectType.ADD_TO_DRAW_TOP, 2, Target.ALL_PLAYERS, card=DAZED),
    )),
    EnemyMove("double_hit", (3,), (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
        Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
    )),
    EnemyMove("hit_and_block", (4,), (
        Effect(EffectType.DEAL_DAMAGE, 5, Target.PLAYER),
        Effect(EffectType.GAIN_BLOCK, 5, Target.ENEMY),
    )),
    EnemyMove("big_hit", (5,), (
        Effect(EffectType.DEAL_DAMAGE, 7, Target.PLAYER),
    )),
    EnemyMove("hit_and_weak", (6,), (
        Effect(EffectType.DEAL_DAMAGE, 4, Target.PLAYER),
        Effect(EffectType.APPLY_WEAK, 1, Target.PLAYER),
    )),
), prebattle_effects=(
    Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=REACTIVE),
))
