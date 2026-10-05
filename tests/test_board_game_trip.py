from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, TRIP


def test_trip_applies_two_vulnerable_and_exhausts():
    state = new_game(deck=(TRIP.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_vulnerable, result.energy) == (2, 1)
    assert result.exhaust_pile == [TRIP.key]


def test_upgraded_trip_applies_three_vulnerable():
    upgraded = TRIP.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_vulnerable == 3
    assert result.exhaust_pile == [upgraded.key]
