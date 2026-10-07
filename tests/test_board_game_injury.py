import pytest

from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS


def test_injury_is_blank_unplayable_curse():
    injury = CARDS["BGInjury"]
    assert injury.playable is False
    assert injury.effects == ()
    assert injury.end_turn_effects == ()
    state = new_game(deck=(injury.key,), cards=CARDS, hand_size=1,
                     enemy_attack=0)
    with pytest.raises(ValueError):
        step(state, PlayCard(0))
    result = step(state, EndTurn())
    assert result.player_hp == state.player_hp
