from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.content.board_game.relics import LANTERN


def test_lantern_grants_one_energy_only_on_first_turn():
    first = new_game(relics=(LANTERN,))
    assert first.energy == 4
    assert step(first, EndTurn()).energy == 3
