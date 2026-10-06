from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.actions import UsePotion
from spire_rl.game.content.board_game.potions import STEROID_POTION


def test_steroid_potion_grants_one_strength_for_this_turn():
    state = new_game(potions=(STEROID_POTION,))
    boosted = step(state, UsePotion(0))
    assert (boosted.player_strength, boosted.temporary_strength, boosted.potions) == (1, 1, [])
    expired = step(boosted, EndTurn())
    assert (expired.player_strength, expired.temporary_strength) == (0, 0)
