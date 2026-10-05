from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DAZED, OVERCLOCK


def test_overclock_draws_two_and_adds_dazed_to_discard():
    state = new_game(deck=(OVERCLOCK.key,) * 3, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, len(result.hand)) == (3, 2)
    assert result.discard_pile == [DAZED.key, OVERCLOCK.key]


def test_upgraded_overclock_draws_three():
    upgraded = OVERCLOCK.upgraded()
    state = new_game(deck=(upgraded.key,) * 4, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert len(result.hand) == 3
    assert result.discard_pile == [DAZED.key, upgraded.key]
