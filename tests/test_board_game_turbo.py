from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DAZED, TURBO


def test_turbo_gains_two_energy_adds_dazed_and_exhausts():
    state = new_game(deck=(TURBO.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.energy == 5
    assert result.discard_pile == [DAZED.key]
    assert result.exhaust_pile == [TURBO.key]


def test_upgraded_turbo_gains_three_energy():
    upgraded = TURBO.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.energy == 6
    assert result.discard_pile == [DAZED.key]
    assert result.exhaust_pile == [upgraded.key]
