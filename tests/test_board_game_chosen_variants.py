"""Chosen's two registered HP values share the source move script."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game.content.board_game.enemies import CHOSEN_VARIANTS, ENEMIES
from spire_rl.game.content.board_game.enemies.chosen import make_chosen


def test_chosen_hp_variants_share_moves_and_have_distinct_numeric_inputs():
    assert [enemy.hp for enemy in CHOSEN_VARIANTS] == [14, 16]
    assert all(ENEMIES[enemy.key] is enemy for enemy in CHOSEN_VARIANTS)
    assert CHOSEN_VARIANTS[0].scripted_moves == CHOSEN_VARIANTS[1].scripted_moves
    assert any(token.kind == 6 and token.amount == math.log1p(16)
               for token in mechanic_tokens(CHOSEN_VARIANTS[1]))
    with pytest.raises(ValueError, match="unsupported Chosen"):
        make_chosen(15)
