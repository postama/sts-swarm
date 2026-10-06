from spire_rl.game import UsePotion, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED
from spire_rl.game.content.board_game.potions import SWIFT_POTION


def test_swift_potion_is_consumed_and_applies_its_effect():
    state = new_game(deck=(STRIKE_RED.key,) * 4, cards=CARDS, hand_size=1, potions=(SWIFT_POTION,))
    result = step(state, UsePotion(0))
    assert len(result.hand) == 4
    assert result.potions == []
