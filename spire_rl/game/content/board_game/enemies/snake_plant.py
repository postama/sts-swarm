"""Snake Plant; source: monsters/bgcity/BGSnakePlant.java.

Bestiary-Monsters.json specifies area damage for the second hit from Ascension
7. The pinned Java monster leaves this change as a TODO.
"""

from ....definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target


def _snake_plant(key: str, second_hit_target: Target) -> EnemyDefinition:
    return EnemyDefinition(key, hp=17, attack=0, moves=(
        EnemyMove("chompy_chomps", (1, 2, 3, 4), (
            Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
            Effect(EffectType.DEAL_DAMAGE, 2, second_hit_target),
        )),
        EnemyMove("spores", (5, 6), (
            Effect(EffectType.APPLY_WEAK, 2, Target.PLAYER),
        )),
    ))


ENEMY = _snake_plant("BGSnakePlant", Target.PLAYER)
ASCENSION_7 = _snake_plant("BGSnakePlant_A7", Target.ALL_PLAYERS)
VARIANTS = (ENEMY, ASCENSION_7)


def make_snake_plant(ascension: int = 0) -> EnemyDefinition:
    return ASCENSION_7 if ascension >= 7 else ENEMY
