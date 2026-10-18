"""The pinned mod's separate twenty-card physical boss relic deck."""

from spire_rl.game.boss_relic_deck import (BOARD_GAME_BOSS_RELIC_DECK,
                                           draw_boss_relic_key,
                                           shuffled_boss_relic_deck)
from spire_rl.game.content.board_game.relics import RELICS


def test_source_boss_deck_has_twenty_registered_playable_relics():
    assert len(BOARD_GAME_BOSS_RELIC_DECK) == 20
    assert len(set(BOARD_GAME_BOSS_RELIC_DECK)) == 20
    assert set(BOARD_GAME_BOSS_RELIC_DECK) <= RELICS.keys()
    assert "BGEternal Feather" not in BOARD_GAME_BOSS_RELIC_DECK


def test_boss_deck_shuffle_and_draw_are_deterministic_and_rotate():
    deck = shuffled_boss_relic_deck(42)
    assert deck == shuffled_boss_relic_deck(42)
    assert set(deck) == set(BOARD_GAME_BOSS_RELIC_DECK)
    key, rotated = draw_boss_relic_key(deck)
    assert key == deck[0]
    assert rotated == deck[1:] + deck[:1]
