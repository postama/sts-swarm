from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, CLUMSY


def test_clumsy_cannot_be_played_and_exhausts_at_turn_end():
    assert CARDS[CLUMSY.key] is CLUMSY
    state = new_game(deck=(CLUMSY.key,), cards={CLUMSY.key: CLUMSY}, hand_size=1,
                     enemy_attack=0)
    assert PlayCard(0) not in legal_actions(state)
    after = step(state, EndTurn())
    assert after.exhaust_pile == [CLUMSY.key]
    assert CLUMSY.key not in after.hand + after.draw_pile + after.discard_pile
    assert state.exhaust_pile == []


def test_clumsy_encoder_marks_unplayable_and_ethereal():
    kinds = {token.kind for token in mechanic_tokens(CLUMSY)}
    assert {9, 10} <= kinds
