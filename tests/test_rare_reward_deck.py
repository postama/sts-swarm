"""Physical character rare-card pools and source draw/remove behavior."""

from collections import Counter

import pytest

from spire_rl.game import BoardGameClass, new_run
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.rare_reward_deck import (RARE_CARDS, draw_rare_offer,
                                             remove_rare_reward_copy,
                                             shuffled_rare_reward_deck)


def test_each_character_has_15_distinct_source_rare_cards():
    assert set(RARE_CARDS) == set(BoardGameClass)
    for character, pool in RARE_CARDS.items():
        assert len(pool) == len(set(pool)) == 15
        assert Counter(shuffled_rare_reward_deck(character, 17)) == Counter(pool)
        assert shuffled_rare_reward_deck(character, 17) == shuffled_rare_reward_deck(character, 17)
    assert set(RARE_CARDS[BoardGameClass.SILENT]) - set(CARDS) == {
        "BGCorpseExplosion", "BGDoppelganger"}
    assert all(set(pool) <= set(CARDS) for character, pool in RARE_CARDS.items()
               if character != BoardGameClass.SILENT)


def test_draw_rotates_every_card_and_deduplicates_preview_then_claim_removes_copy():
    offer, deck = draw_rare_offer(("A", "B", "C"), 5)
    assert offer == ("A", "B", "C")
    assert deck == ("C", "A", "B")
    assert remove_rare_reward_copy(deck, "A") == ("C", "B")
    assert deck == ("C", "A", "B")
    with pytest.raises(ValueError, match="not in"):
        remove_rare_reward_copy(deck, "Z")


def test_run_character_sets_its_own_rare_deck_and_preserves_catalog():
    run = new_run((), {}, player_hp=10, character=BoardGameClass.WATCHER,
                  rare_reward_seed=9)
    assert run.rare_reward_deck == shuffled_rare_reward_deck(BoardGameClass.WATCHER, 9)
    assert run.reward_card_catalog["BGBrilliance"] is CARDS["BGBrilliance"]
    assert new_run((), {}, player_hp=10).rare_reward_deck == ()
    with pytest.raises(ValueError, match="character"):
        new_run((), {}, player_hp=10, character="watcher")
