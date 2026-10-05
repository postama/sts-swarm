from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import BACKFLIP, CARDS


def test_backflip_grants_one_block_and_draws_two():
    state = new_game(deck=(BACKFLIP.key,) * 3, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy, len(result.hand)) == (1, 2, 2)


def test_upgraded_backflip_grants_two_block_and_draws_two():
    upgraded = BACKFLIP.upgraded()
    state = new_game(deck=(upgraded.key,) * 3, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy, len(result.hand)) == (2, 2, 2)
