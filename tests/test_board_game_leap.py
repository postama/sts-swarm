from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, LEAP


def test_leap_grants_two_block_for_one_energy():
    state = new_game(deck=(LEAP.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy) == (2, 2)
