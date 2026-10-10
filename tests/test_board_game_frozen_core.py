from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.content.board_game.relics import FROZEN_CORE
from spire_rl.game.content.board_game.powers import METALLICIZE_2


def test_frozen_core_grants_block_each_end_turn():
    state = new_game(relics=(FROZEN_CORE,), enemy_attack=2)
    assert state.player_metallicize == 1
    assert state.power_stacks[METALLICIZE_2.key] == 1
    after = step(state, EndTurn())
    assert after.player_hp == 29
    after = step(after, EndTurn())
    assert after.player_hp == 28
