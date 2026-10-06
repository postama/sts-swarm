from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.content.board_game.relics import ORICHALCUM


def test_orichalcum_grants_one_block_only_when_unblocked():
    state = new_game(relics=(ORICHALCUM,), enemy_attack=2)
    assert step(state, EndTurn()).player_hp == 29
    state.block = 1
    assert step(state, EndTurn()).player_hp == 29
    state.block = 2
    assert step(state, EndTurn()).player_hp == 30
