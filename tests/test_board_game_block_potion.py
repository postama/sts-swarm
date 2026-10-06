from spire_rl.game import UsePotion, new_game, step
from spire_rl.game.content.board_game.potions import BLOCK_POTION


def test_block_potion_is_consumed_and_applies_its_effect():
    state = new_game(potions=(BLOCK_POTION,))
    result = step(state, UsePotion(0))
    assert result.block == 2
    assert result.potions == []
