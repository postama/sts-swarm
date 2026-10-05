from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.content.board_game.relics import ANCHOR


def test_anchor_grants_two_block_only_at_combat_start():
    state = new_game(deck=("strike",), hand_size=1, relics=(ANCHOR,), enemy_attack=1)
    assert state.block == 2
    state = step(state, EndTurn())
    assert (state.player_hp, state.block) == (30, 0)
