"""Source colorless reward cards use a separate rotating physical deck."""

import pytest

from spire_rl.game.colorless_reward_deck import (
    COLORLESS_REWARD_CARDS, draw_colorless_offer,
    remove_colorless_reward_copy, shuffled_colorless_reward_deck)
from spire_rl.game.content.board_game.cards import CARDS


def test_source_pool_contains_playable_colorless_cards():
    assert len(COLORLESS_REWARD_CARDS) == 22
    assert len(set(COLORLESS_REWARD_CARDS)) == 22
    assert set(COLORLESS_REWARD_CARDS) <= set(CARDS)
    assert shuffled_colorless_reward_deck(7) == shuffled_colorless_reward_deck(7)
    assert set(shuffled_colorless_reward_deck(7)) == set(COLORLESS_REWARD_CARDS)


def test_colorless_preview_rotates_and_claim_removes_one_copy():
    deck = ("A", "B", "C", "D")
    offer, rotated = draw_colorless_offer(deck)
    assert offer == ("A", "B", "C")
    assert rotated == ("D", "A", "B", "C")
    assert remove_colorless_reward_copy(rotated, "B") == ("D", "A", "C")
    assert draw_colorless_offer(("A",), 3) == (("A", "A", "A"), ("A",))


def test_invalid_colorless_draw_and_removal_fail():
    with pytest.raises(ValueError, match="positive count"):
        draw_colorless_offer((), 3)
    with pytest.raises(ValueError, match="not in"):
        remove_colorless_reward_copy(("A",), "B")
