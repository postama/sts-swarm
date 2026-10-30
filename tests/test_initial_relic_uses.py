"""Combat setup preserves relic charges spent before the first turn."""

import pytest

from spire_rl.game import UseRelic, legal_actions, new_game
from spire_rl.game.content.board_game.relics import GAMBLING_CHIP


def test_initial_relic_use_locks_die_and_prevents_second_activation():
    state = new_game(seed=4, deck=(), relics=(GAMBLING_CHIP,),
                     initial_relic_uses=(1,), enemy_attack=0)
    assert state.relic_uses == [1]
    assert state.die_roll_locked
    assert UseRelic(0) not in legal_actions(state)


@pytest.mark.parametrize("uses", ((), (-1,), (True,), (1, 0)))
def test_initial_relic_uses_rejects_invalid_counts(uses):
    with pytest.raises(ValueError, match="initial relic uses"):
        new_game(deck=(), relics=(GAMBLING_CHIP,), initial_relic_uses=uses)
