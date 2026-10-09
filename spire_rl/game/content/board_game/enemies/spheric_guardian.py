"""Spheric Guardian; source: monsters/bgcity/BGSphericGuardian.java."""

from ....definitions import (Effect, EffectType, EnemyDefinition,
                             ScriptedEnemyMove, Target)


ENEMY = EnemyDefinition("BGSphericGuardian", hp=5, attack=0,
                        prebattle_effects=(
                            Effect(EffectType.GAIN_BARRICADE, 0, Target.ENEMY),
                            Effect(EffectType.GAIN_BLOCK, 10, Target.ENEMY),
                        ), scripted_moves=(
                            ScriptedEnemyMove("hardened_slam", (
                                Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
                                Effect(EffectType.GAIN_BLOCK, 5, Target.ENEMY),
                            )),
                            ScriptedEnemyMove("heavy_slam", (
                                Effect(EffectType.DEAL_DAMAGE, 5, Target.PLAYER),
                            )),
                        ), scripted_loop_start=0)
