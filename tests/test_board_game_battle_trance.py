from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import BATTLE_TRANCE, CARDS


def test_battle_trance_draws_three_then_prevents_further_draws():
    state = new_game(deck=(BATTLE_TRANCE.key,) * 4, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, len(result.hand), result.no_draw) == (3, 3, True)


def test_upgraded_battle_trance_draws_four():
    upgraded = BATTLE_TRANCE.upgraded()
    state = new_game(deck=(upgraded.key,) * 5, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (len(result.hand), result.no_draw) == (4, True)
