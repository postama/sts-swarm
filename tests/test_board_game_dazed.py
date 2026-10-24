from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardKind, EndTurn, legal_actions, new_game, step
from spire_rl.game.definitions import CardTag
from spire_rl.game.content.board_game.cards import CARDS, DAZED


def test_dazed_cannot_be_played_and_disappears_at_turn_end():
    assert DAZED.kind == CardKind.STATUS
    assert any(token.card_kind == CardKind.STATUS for token in mechanic_tokens(DAZED))
    assert any(token.card_tag == CardTag.BOARD_GAME_STATUS for token in mechanic_tokens(DAZED))
    state = new_game(deck=(DAZED.key,), cards=CARDS, hand_size=1)
    assert legal_actions(state) == (EndTurn(),)
    result = step(state, EndTurn())
    assert DAZED.key not in result.hand + result.draw_pile + result.discard_pile
    assert result.exhaust_pile == []
