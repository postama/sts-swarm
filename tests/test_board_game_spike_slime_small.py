from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.content.board_game.enemies import SPIKE_SLIME_SMALL


def test_small_spike_slime_has_three_hp_and_attacks_for_one():
    state = new_game(enemy=SPIKE_SLIME_SMALL)
    assert (state.enemy_hp, state.enemy_attack) == (3, 1)
    after = step(state, EndTurn())
    assert after.player_hp == state.player_hp - 1
