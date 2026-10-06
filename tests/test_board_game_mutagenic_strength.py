from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.content.board_game.relics import MUTAGENIC_STRENGTH


def test_mutagenic_strength_only_lasts_first_turn():
    state = new_game(relics=(MUTAGENIC_STRENGTH,))
    assert (state.player_strength, state.temporary_strength) == (1, 1)
    state = step(state, EndTurn())
    assert (state.player_strength, state.temporary_strength) == (0, 0)
