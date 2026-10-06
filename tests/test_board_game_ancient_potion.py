from spire_rl.game import UsePotion, new_game, step
from spire_rl.game.content.board_game.potions import ANCIENT_POTION


def test_ancient_potion_removes_player_weak_and_vulnerable():
    state = new_game(potions=(ANCIENT_POTION,))
    state.player_weak = 2
    state.player_vulnerable = 1
    result = step(state, UsePotion(0))
    assert (result.player_weak, result.player_vulnerable, result.potions) == (0, 0, [])
