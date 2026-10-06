from spire_rl.game import new_game
from spire_rl.game.content.board_game.cards import STRIKE_GREEN
from spire_rl.game.content.board_game.relics import RING_OF_THE_SERPENT


def test_ring_of_the_serpent_increases_each_turn_hand_size():
    state = new_game(deck=(STRIKE_GREEN.key,) * 5, cards={STRIKE_GREEN.key: STRIKE_GREEN},
                     hand_size=2, relics=(RING_OF_THE_SERPENT,))
    assert (state.hand_size, len(state.hand)) == (3, 3)
