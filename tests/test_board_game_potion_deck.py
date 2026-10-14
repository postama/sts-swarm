from collections import Counter

import pytest

from spire_rl.game import EnemyDefinition, begin_combat, new_game, new_run
from spire_rl.game.potion_deck import (BOARD_GAME_POTION_DECK, draw_potion_key,
                                       shuffled_potion_deck)


def test_board_game_deck_has_source_physical_copies_and_cycles() -> None:
    assert len(BOARD_GAME_POTION_DECK) == 29
    assert Counter(BOARD_GAME_POTION_DECK)["BGBlock Potion"] == 2
    assert Counter(BOARD_GAME_POTION_DECK)["BGEntropicBrew"] == 1
    deck = shuffled_potion_deck(17)
    assert Counter(deck) == Counter(BOARD_GAME_POTION_DECK)
    assert deck == shuffled_potion_deck(17)
    original = deck
    drawn = []
    for _ in range(len(deck)):
        key, deck = draw_potion_key(deck)
        drawn.append(key)
    assert tuple(drawn) == original
    assert deck == original
    with pytest.raises(ValueError, match="empty"):
        draw_potion_key(())


def test_potion_deck_and_capacity_pass_from_run_to_combat_and_clone() -> None:
    deck = ("BGFire Potion", "BGSwift Potion")
    run = new_run((), {}, player_hp=10, potion_deck=deck, potion_capacity=2)
    combat = begin_combat(run, EnemyDefinition("dummy", 10, 0), seed=11)
    assert combat.potion_deck == deck
    assert combat.potion_capacity == 2
    assert combat.clone().potion_deck == deck
    assert new_game(seed=11).potion_deck == shuffled_potion_deck(11)
    with pytest.raises(ValueError, match="potion deck"):
        new_run((), {}, player_hp=10, potion_deck=())
