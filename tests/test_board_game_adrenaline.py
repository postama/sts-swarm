from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import ADRENALINE, CARDS


def test_adrenaline_gains_one_energy_draws_two_and_exhausts():
    state = new_game(deck=(ADRENALINE.key,) * 3, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, len(result.hand)) == (4, 2)
    assert result.exhaust_pile == [ADRENALINE.key]


def test_upgraded_adrenaline_gains_two_energy():
    upgraded = ADRENALINE.upgraded()
    state = new_game(deck=(upgraded.key,) * 3, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, len(result.hand)) == (5, 2)
    assert result.exhaust_pile == [upgraded.key]
