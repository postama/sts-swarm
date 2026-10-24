"""Maw ascension variants; source: monsters/bgbeyond/BGMaw.java.

The source's later bite intent advertises three hits, but takeTurn keeps
multiCount at two; these definitions follow the executed damage actions.
The bestiary marks the opening roar as acting last, with area Vulnerable and
area damage from Ascension 7. The pinned mod affects only its local player.
"""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)


def make_maw(ascension: int = 0) -> EnemyDefinition:
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    opening = ((Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_PLAYERS),)
               if ascension >= 7 else ()) + (
                   Effect(EffectType.APPLY_VULNERABLE, 1, Target.ALL_PLAYERS),
               )
    return EnemyDefinition(f"BGMaw{'_a7' if ascension >= 7 else ''}",
                           hp=28, attack=0, scripted_moves=(
                               ScriptedEnemyMove("roar", opening,
                                                 acts_last=True),
                               ScriptedEnemyMove("bite_twice", (
                                   Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
                                   Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
                               )),
                               ScriptedEnemyMove("strengthen", (
                                   Effect(EffectType.GAIN_STRENGTH, 2, Target.ENEMY),
                               )),
                               ScriptedEnemyMove("slam", (
                                   Effect(EffectType.DEAL_DAMAGE,
                                          8 if ascension >= 7 else 6, Target.PLAYER),
                               )),
                           ), scripted_loop_start=1)


VARIANTS = tuple(make_maw(ascension) for ascension in (0, 7))
ENEMY = VARIANTS[0]
