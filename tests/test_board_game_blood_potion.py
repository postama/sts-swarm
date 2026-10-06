from spire_rl.game import UsePotion, new_game, step
from spire_rl.game.content.board_game.potions import BLOOD_POTION


def test_blood_potion_is_consumed_and_applies_its_effect():
    state = new_game(player_hp=3, player_max_hp=5, potions=(BLOOD_POTION,))
    result = step(state, UsePotion(0))
    assert result.player_hp == 5
    assert result.potions == []
