from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, GOOD_INSTINCTS


def test_good_instincts_grants_block_at_zero_cost():
    state = new_game(deck=(GOOD_INSTINCTS.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy) == (1, 3)
