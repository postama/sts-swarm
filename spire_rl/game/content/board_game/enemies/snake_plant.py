"""Snake Plant; source: monsters/bgcity/BGSnakePlant.java."""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target


ENEMY = EnemyDefinition("BGSnakePlant", hp=17, attack=0, moves=(
    EnemyMove("chompy_chomps", (1, 2, 3, 4), (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
        Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
    )),
    EnemyMove("spores", (5, 6), (
        Effect(EffectType.APPLY_WEAK, 2, Target.PLAYER),
    )),
))
