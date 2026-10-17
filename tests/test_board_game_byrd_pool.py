"""The City Byrd pool excludes the fixed five-HP 1S3 variant."""

from spire_rl.game.content.board_game.encounters.byrd_pool import POOL


def test_byrd_pool_matches_source_three_patterns():
    assert [enemy.key for enemy in POOL.variants] == [
        "BGByrd_S13_4", "BGByrd_S31_4", "BGByrd_31S_4"]
