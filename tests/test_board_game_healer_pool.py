"""Healer pool holds the two pinned City move patterns."""

from spire_rl.game.content.board_game.encounters.healer_pool import POOL


def test_healer_pool_matches_source_patterns():
    assert [enemy.key for enemy in POOL.variants] == [
        "BGHealer_H2S", "BGHealer_2SH"]
