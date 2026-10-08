from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, EndTurn, PlayCard, new_game, step


REBOUND = CardDefinition("rebound-test", 0, (), rebound=True)


def test_rebound_returns_played_card_to_draw_top_and_draws_it_next_turn():
    state = new_game(deck=(REBOUND.key,), cards={REBOUND.key: REBOUND},
                     hand_size=1, enemy_attack=0)
    played = step(state, PlayCard(0))
    assert played.draw_pile[-1] == REBOUND.key
    assert REBOUND.key not in played.discard_pile + played.exhaust_pile
    next_turn = step(played, EndTurn())
    assert REBOUND.key in next_turn.hand


def test_rebound_is_a_distinct_encoder_input():
    tokens = mechanic_tokens(REBOUND)
    assert any(token.kind == 26 for token in tokens)
    assert not any(token.kind == 26 for token in mechanic_tokens(
        CardDefinition("ordinary-test", 0, ())))
    assert SemanticEntityEncoder()(REBOUND).shape == (64,)
