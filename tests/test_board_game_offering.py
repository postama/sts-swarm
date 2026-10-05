from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, OFFERING


def test_offering_loses_hp_gains_energy_draws_and_exhausts():
    state = new_game(deck=(OFFERING.key,) * 4, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.player_hp, result.energy, len(result.hand)) == (29, 5, 3)
    assert result.exhaust_pile == [OFFERING.key]


def test_upgraded_offering_draws_five():
    upgraded = OFFERING.upgraded()
    state = new_game(deck=(upgraded.key,) * 6, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.player_hp, result.energy, len(result.hand)) == (29, 5, 5)
    assert result.exhaust_pile == [upgraded.key]
