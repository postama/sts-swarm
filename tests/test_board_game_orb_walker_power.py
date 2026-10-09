from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, EnemyDefinition,
                           Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import ORB_WALKER, POWERS


def test_orb_walker_power_grants_strength_after_each_enemy_turn():
    enemy = EnemyDefinition("power_test", hp=10, attack=1, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=ORB_WALKER),
    ))
    state = new_game(deck=(), enemy=enemy)
    assert (state.enemy_strength, state.enemy_attack) == (0, 1)
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_strength, state.enemy_attack) == (29, 1, 1)
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_strength) == (27, 2)


def test_orb_walker_power_encodes_enemy_turn_timing_and_strength():
    assert POWERS[ORB_WALKER.key] is ORB_WALKER
    tokens = mechanic_tokens(ORB_WALKER)
    assert any(token.trigger == Trigger.ENEMY_TURN_END for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.target == Target.ENEMY for token in tokens)
