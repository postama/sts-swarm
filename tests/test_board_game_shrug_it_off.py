from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SHRUG_IT_OFF


def test_shrug_it_off_grants_block_and_draws_one():
    state = new_game(deck=(SHRUG_IT_OFF.key,) * 2, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy, len(result.hand)) == (2, 2, 1)


def test_upgraded_shrug_it_off_grants_three_block_and_draws_one():
    upgraded = SHRUG_IT_OFF.upgraded()
    state = new_game(deck=(upgraded.key,) * 2, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy, len(result.hand)) == (3, 2, 1)
