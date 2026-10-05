from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SKIM


def test_skim_draws_three_cards_for_one_energy():
    state = new_game(deck=(SKIM.key,) * 4, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, len(result.hand)) == (2, 3)


def test_upgraded_skim_draws_four_cards():
    upgraded = SKIM.upgraded()
    state = new_game(deck=(upgraded.key,) * 5, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, len(result.hand)) == (2, 4)
