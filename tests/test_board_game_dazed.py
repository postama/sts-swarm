from spire_rl.game import EndTurn, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DAZED


def test_dazed_cannot_be_played_and_disappears_at_turn_end():
    state = new_game(deck=(DAZED.key,), cards=CARDS, hand_size=1)
    assert legal_actions(state) == (EndTurn(),)
    result = step(state, EndTurn())
    assert DAZED.key not in result.hand + result.draw_pile + result.discard_pile
    assert result.exhaust_pile == []
