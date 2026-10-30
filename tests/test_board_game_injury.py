import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardKind, EndTurn, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS


def test_injury_is_blank_unplayable_curse():
    injury = CARDS["BGInjury"]
    assert injury.playable is False
    assert injury.effects == ()
    assert injury.end_turn_effects == ()
    assert injury.kind == CardKind.CURSE
    assert any(token.card_kind == CardKind.CURSE for token in mechanic_tokens(injury))
    state = new_game(deck=(injury.key,), cards=CARDS, hand_size=1,
                     enemy_attack=0)
    with pytest.raises(ValueError):
        step(state, PlayCard(0))
    result = step(state, EndTurn())
    assert result.player_hp == state.player_hp
    assert result.hand == [injury.key]
    assert result.exhaust_pile == []
    assert legal_actions(result) == (EndTurn(),)
