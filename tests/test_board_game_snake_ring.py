from spire_rl.game import new_game
from spire_rl.game.content.board_game.cards import STRIKE_GREEN
from spire_rl.game.content.board_game.relics import SNAKE_RING


def test_ring_of_the_snake_draws_two_extra_at_combat_start():
    state = new_game(deck=(STRIKE_GREEN.key,) * 5, cards={STRIKE_GREEN.key: STRIKE_GREEN},
                     hand_size=2, relics=(SNAKE_RING,))
    assert (len(state.hand), len(state.draw_pile)) == (4, 1)
