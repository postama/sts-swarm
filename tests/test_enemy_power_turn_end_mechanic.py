from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, EnemyDefinition,
                           PowerDefinition, Target, Trigger, TriggeredEffect,
                           new_game, step)
from spire_rl.game.definitions import ScriptedEnemyMove


def test_enemy_power_triggers_after_attack_and_scales_with_stacks():
    power = PowerDefinition("growing", (), (
        TriggeredEffect(Trigger.ENEMY_TURN_END, 1.0, (
            Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
        ), scale_with_power_stacks=True),
    ))
    enemy = EnemyDefinition("growing_enemy", hp=10, attack=0, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 2, Target.ENEMY, power=power),
    ), scripted_moves=(ScriptedEnemyMove("hit", (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
    )),))
    initial = new_game(deck=(), enemy=enemy)
    assert (initial.enemy_attack, initial.enemy_strength,
            initial.enemy_power_stacks) == (1, 0, {power.key: 2})
    first = step(initial, EndTurn())
    assert (first.player_hp, first.enemy_strength, first.enemy_attack) == (29, 2, 3)
    second = step(first, EndTurn())
    assert (second.player_hp, second.enemy_strength, second.enemy_attack) == (26, 4, 5)
    assert initial.enemy_strength == 0
    assert first.enemy_strength == 2
    tokens = mechanic_tokens(enemy)
    assert any(token.trigger == Trigger.ENEMY_TURN_END for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.target == Target.ENEMY for token in tokens)
