from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS


def test_regret_is_unplayable_and_retained_at_turn_end():
    state = new_game(deck=("BGRegret", "BGStrike_R"), cards=CARDS,
                     hand_size=2, enemy_attack=0)
    assert CARDS["BGRegret"].playable is False
    try:
        step(state, PlayCard(state.hand.index("BGRegret")))
    except ValueError:
        pass
    else:
        raise AssertionError("Regret must be unplayable")
    result = step(state, EndTurn())
    assert "BGRegret" in result.hand
    assert "BGRegret" not in result.discard_pile
