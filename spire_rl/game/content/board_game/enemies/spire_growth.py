"""Spire Growth; source: monsters/bgbeyond/BGSpireGrowth.java."""

from ....definitions import (Effect, EffectType, EnemyDefinition, EnemyMove,
                             ScriptedEnemyMove, Target)


ENEMY = EnemyDefinition("BGSerpent", hp=28, attack=0,
                        scripted_moves=(ScriptedEnemyMove("opening_stun", ()),),
                        moves=(
                            EnemyMove("quick_tackle", (1, 2, 3), (
                                Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
                                Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),
                            )),
                            EnemyMove("smash", (4, 5, 6), (
                                Effect(EffectType.DEAL_DAMAGE, 4, Target.PLAYER),
                                Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
                            )),
                        ))
