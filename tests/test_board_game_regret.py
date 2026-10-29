from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.definitions import CardKind


def test_regret_is_unplayable_and_retained_at_turn_end():
    state = new_game(deck=("BGRegret", "BGStrike_R"), cards=CARDS,
                     hand_size=2, enemy_attack=0)
    assert CARDS["BGRegret"].playable is False
    assert PlayCard(state.hand.index("BGRegret")) not in legal_actions(state)
    result = step(state, EndTurn())
    assert "BGRegret" in result.hand
    assert "BGRegret" not in result.discard_pile


def test_regret_remains_retained_across_turns_and_encodes_retain():
    state = new_game(deck=("BGRegret", "BGStrike_R"), cards=CARDS,
                     hand_size=2, enemy_attack=0)
    first = step(state, EndTurn())
    second = step(first, EndTurn())
    assert first.hand.count("BGRegret") == 1
    assert second.hand.count("BGRegret") == 1
    assert second.cards["BGRegret"].kind == CardKind.CURSE
    assert any(token.kind == 8 for token in mechanic_tokens(CARDS["BGRegret"]))
