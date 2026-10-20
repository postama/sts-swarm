"""Shared non-boss relic deck follows AbstractBGRelic's physical draw rule."""

from collections import Counter

import pytest

from spire_rl.game.relic_deck import (BOARD_GAME_RELIC_DECK, draw_relic_key,
                                      remove_relic_copy,
                                      shuffled_relic_deck)
from spire_rl.game.run import new_run


def test_source_deck_has_58_relic_copies_and_reproducible_order():
    assert len(BOARD_GAME_RELIC_DECK) == 58
    assert len(set(BOARD_GAME_RELIC_DECK)) == 58
    assert Counter(shuffled_relic_deck(17)) == Counter(BOARD_GAME_RELIC_DECK)
    assert shuffled_relic_deck(17) == shuffled_relic_deck(17)
    assert shuffled_relic_deck(17) != shuffled_relic_deck(18)
    assert "BGTheCourier" in BOARD_GAME_RELIC_DECK
    assert "BGWingedGreaves" in BOARD_GAME_RELIC_DECK


def test_draw_recycles_relic_to_bottom_even_after_full_cycle():
    deck = ("BGAnchor", "BGAkabeko", "BGBlood Vial")
    draws = []
    for _ in range(4):
        key, deck = draw_relic_key(deck)
        draws.append(key)
    assert draws == ["BGAnchor", "BGAkabeko", "BGBlood Vial", "BGAnchor"]
    assert deck == ("BGAkabeko", "BGBlood Vial", "BGAnchor")


def test_empty_deck_rejected():
    with pytest.raises(ValueError, match="empty"):
        draw_relic_key(())


def test_discard_removes_one_physical_copy_after_a_draw():
    drawn, rotated = draw_relic_key(("BGOld Coin", "BGAnchor"))
    assert drawn == "BGOld Coin"
    assert remove_relic_copy(rotated, drawn) == ("BGAnchor",)
    with pytest.raises(ValueError, match="not in"):
        remove_relic_copy(("BGAnchor",), drawn)


def test_run_keeps_independently_seeded_physical_relic_deck():
    first = new_run((), {}, player_hp=10, relic_seed=13)
    second = new_run((), {}, player_hp=10, relic_seed=13)
    assert first.relic_deck == second.relic_deck
    assert first.relic_deck == shuffled_relic_deck(13)
    assert new_run((), {}, player_hp=10, relic_deck=("BGAnchor",)).relic_deck == ("BGAnchor",)
    with pytest.raises(ValueError, match="relic deck"):
        new_run((), {}, player_hp=10, relic_deck=())
