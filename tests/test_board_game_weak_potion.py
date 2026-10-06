from spire_rl.game import UsePotion, new_game, step
from spire_rl.game.content.board_game.potions import WEAK_POTION


def test_weak_potion_is_consumed_and_applies_its_effect():
    state = new_game(potions=(WEAK_POTION,))
    result = step(state, UsePotion(0))
    assert result.enemy_weak == 2
    assert result.potions == []
