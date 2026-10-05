from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED


def test_ironclad_strike_base_card():
    state = new_game(deck=(STRIKE_RED.key,), cards=CARDS, hand_size=1)
    next_state = step(state, PlayCard(0))
    assert (STRIKE_RED.cost, next_state.enemy_hp, next_state.energy) == (1, 29, 2)
