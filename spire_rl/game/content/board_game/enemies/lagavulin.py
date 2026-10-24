"""Lagavulin; source: monsters/bgexordium/BGLagavulin.java.

At ascension zero it sleeps for one turn, or is Stunned for that turn when
damaged first. Higher ascensions open with Siphon Soul. The source's A18
debuff variable is unused by takeTurn, so A12 and A18 share behavior.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)


_ATTACK = Effect(EffectType.DEAL_DAMAGE, 4, Target.ALL_PLAYERS)
_STRENGTH = Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY)
_WEAK = Effect(EffectType.APPLY_WEAK, 2, Target.ALL_PLAYERS)


def make_lagavulin(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    if ascension == 0:
        moves = (
            ScriptedEnemyMove("sleep", ()),
            ScriptedEnemyMove("attack", (_ATTACK,)),
            ScriptedEnemyMove("attack", (_ATTACK,)),
            ScriptedEnemyMove("siphon_soul", (_WEAK, _STRENGTH)),
        )
        return EnemyDefinition("BGLagavulin", 22, 0,
                               scripted_moves=moves, scripted_loop_start=1,
                               on_first_hp_loss_move=ScriptedEnemyMove("stunned", ()))
    if ascension < 12:
        moves = (
            ScriptedEnemyMove("siphon_soul", (_WEAK,)),
            ScriptedEnemyMove("attack", (_ATTACK,)),
            ScriptedEnemyMove("attack_and_strength", (_ATTACK, _STRENGTH)),
        )
        return EnemyDefinition("BGLagavulin_a1", 22, 0,
                               scripted_moves=moves, scripted_loop_start=0)
    moves = (
        ScriptedEnemyMove("siphon_soul", (_WEAK,)),
        ScriptedEnemyMove("attack_and_strength", (_ATTACK, _STRENGTH)),
        ScriptedEnemyMove("attack", (_ATTACK,)),
    )
    return EnemyDefinition("BGLagavulin_a12", 24, 0,
                           scripted_moves=moves, scripted_loop_start=0)


VARIANTS = tuple(make_lagavulin(ascension) for ascension in (0, 1, 12))
ENEMY = VARIANTS[0]
