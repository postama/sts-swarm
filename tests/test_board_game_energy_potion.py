from spire_rl.game import UsePotion, new_game, step
from spire_rl.game.content.board_game.potions import ENERGY_POTION


def test_energy_potion_is_consumed_and_applies_its_effect():
    state = new_game(potions=(ENERGY_POTION,))
    result = step(state, UsePotion(0))
    assert result.energy == 5
    assert result.potions == []
