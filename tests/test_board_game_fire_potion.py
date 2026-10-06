from spire_rl.game import UsePotion, new_game, step
from spire_rl.game.content.board_game.potions import FIRE_POTION


def test_fire_potion_is_consumed_and_applies_its_effect():
    state = new_game(potions=(FIRE_POTION,))
    result = step(state, UsePotion(0))
    assert result.enemy_hp == 26
    assert result.potions == []
