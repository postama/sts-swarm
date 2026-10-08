"""Red Slaver DV3 encounter; source: monsters/bgexordium/BGRedSlaver.java."""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target
from ..cards.dazed import CARD as DAZED


ENEMY = EnemyDefinition("BGRedSlaver", hp=10, attack=0, moves=(
    EnemyMove("entangle", (1, 2), (
        Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.PLAYER, card=DAZED),
        Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
    )),
    EnemyMove("scrape", (3, 4), (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
        Effect(EffectType.APPLY_VULNERABLE, 1, Target.PLAYER),
    )),
    EnemyMove("stab", (5, 6), (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
    )),
))
