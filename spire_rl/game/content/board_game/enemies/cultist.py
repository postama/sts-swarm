"""Cultist with base-game Ritual; source: monsters/bgexordium/BGCultist.java."""

from ....definitions import (Effect, EffectType, EnemyDefinition, PowerDefinition,
                             ScriptedEnemyMove, Target)


RITUAL = PowerDefinition("Ritual", (Effect(EffectType.GAIN_RITUAL, 1, Target.ENEMY),))

ENEMY = EnemyDefinition("BGCultist", hp=9, attack=0,
                        prebattle_effects=(Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                                                  power=RITUAL),),
                        scripted_moves=(
                            ScriptedEnemyMove("opening_strike", (
                                Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
                                Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
                            )),
                            ScriptedEnemyMove("dark_strike", (
                                Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
                            )),
                        ))
