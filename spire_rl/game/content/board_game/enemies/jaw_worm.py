"""Jaw Worm, difficulty 0; source: monsters/bgexordium/BGJawWorm.java."""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target

ENEMY = EnemyDefinition("BGJawWorm", hp=8, attack=0, moves=(
    EnemyMove("bellow", (1, 2), (
        Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
        Effect(EffectType.GAIN_BLOCK, 2, Target.ENEMY),
    )),
    EnemyMove("thrash", (3, 4), (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
        Effect(EffectType.GAIN_BLOCK, 1, Target.ENEMY),
    )),
    EnemyMove("chomp", (5, 6), (Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),)),
))
