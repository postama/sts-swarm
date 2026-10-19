"""Exordium transition healing precedes Ascension 2, 5, and 9 setup."""

import pytest

from spire_rl.game import BoardGameClass, new_run
from spire_rl.game.content.board_game.cards import ASCENDERS_BANE


@pytest.mark.parametrize("ascension,expected_hp,expected_max,has_bane", (
    (0, 10, 10, False), (2, 9, 9, False), (5, 9, 9, True),
    (6, 6, 9, True), (8, 6, 9, True), (9, 8, 9, True)))
def test_exordium_heal_then_source_startup_order(
        ascension, expected_hp, expected_max, has_bane):
    state = new_run((), {}, player_hp=2, player_max_hp=10,
                    character=BoardGameClass.WATCHER, ascension=ascension)
    assert (state.player_hp, state.player_max_hp) == (
        expected_hp, expected_max)
    assert (ASCENDERS_BANE.key in state.deck) == has_bane


def test_start_heal_caps_at_max_and_does_not_change_input_state():
    cards = {}
    state = new_run((), cards, player_hp=9, player_max_hp=10,
                    character=BoardGameClass.SILENT, ascension=6)
    assert (state.player_hp, state.player_max_hp) == (9, 9)
    assert cards == {}
