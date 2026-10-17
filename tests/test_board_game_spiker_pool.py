"""The Beyond Spiker pool contains the two source move patterns."""

from spire_rl.game.content.board_game.encounters.spiker_pool import POOL


def test_spiker_pool_matches_source_patterns():
    assert [enemy.key for enemy in POOL.variants] == [
        "BGSpiker_2T", "BGSpiker_T2"]
