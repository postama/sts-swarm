from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SEEING_RED


def test_seeing_red_gains_two_energy_then_exhausts():
    state = new_game(deck=(SEEING_RED.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.energy == 4
    assert result.exhaust_pile == [SEEING_RED.key]


def test_upgraded_seeing_red_costs_zero_and_still_exhausts():
    upgraded = SEEING_RED.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.energy == 5
    assert result.exhaust_pile == [upgraded.key]
