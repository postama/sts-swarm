"""Area enemy attacks retain attack mechanics in the solo simulator."""

from spire_rl.game import (Effect, EffectType, EndTurn, EnemyDefinition,
                           Target, new_game, step)
from spire_rl.game.definitions import EnemyMove
from spire_rl.game.engine import _enemy_intended_hit_count, _set_enemy_move_for_roll


def test_area_attack_uses_strength_in_intent_and_damage():
    enemy = EnemyDefinition("area_attacker", 5, 0, moves=(
        EnemyMove("sweep", (1, 2, 3, 4, 5, 6), (
            Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_PLAYERS),)),
    ))
    state = new_game(deck=(), enemy=enemy, player_hp=20)
    state.enemy_strength = 2
    _set_enemy_move_for_roll(state, 1)

    assert state.enemy_attack == 3
    assert _enemy_intended_hit_count(state) == 1
    assert step(state, EndTurn()).player_hp == 17
