from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.content.board_game.enemies import SNEAKY_GREMLIN


def test_sneaky_gremlin_has_two_hp_and_attacks_for_two():
    state = new_game(enemy=SNEAKY_GREMLIN)
    assert (state.enemy_hp, state.enemy_attack) == (2, 2)
    assert step(state, EndTurn()).player_hp == 28
