from spire_rl.game import UsePotion, new_game, step
from spire_rl.game.content.board_game.potions import FEAR_POTION


def test_fear_potion_is_consumed_and_applies_its_effect():
    state = new_game(potions=(FEAR_POTION,))
    result = step(state, UsePotion(0))
    assert result.enemy_vulnerable == 1
    assert result.potions == []
