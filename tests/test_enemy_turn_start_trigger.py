"""Enemy powers can act at the start of their owner's turn."""

from spire_rl.game import (Effect, EffectType, EndTurn, PowerDefinition, Target,
                           Trigger, TriggeredEffect, new_game, step)
from spire_rl.game.definitions import EnemyDefinition


START_POWER = PowerDefinition("test-enemy-turn-start", (), (
    TriggeredEffect(Trigger.ENEMY_TURN, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
    ), scale_with_power_stacks=True),
))
ENEMY = EnemyDefinition("test-enemy-turn-start-enemy", 10, 3, prebattle_effects=(
    Effect(EffectType.APPLY_POWER, 2, Target.ENEMY, power=START_POWER),
))


def test_enemy_turn_start_power_resolves_before_enemy_attack():
    state = new_game(deck=(), enemy=ENEMY)
    state.block = 4
    result = step(state, EndTurn())
    assert (result.player_hp, result.block) == (27, 0)


def test_fatal_turn_start_power_prevents_enemy_move():
    state = new_game(deck=(), enemy=ENEMY, player_hp=4)
    result = step(state, EndTurn())
    assert (result.player_hp, result.enemy_turns_taken) == (0, 0)
