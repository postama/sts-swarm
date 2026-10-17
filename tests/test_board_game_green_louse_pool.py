"""Green Louse patterns match the pinned summon pool."""

from spire_rl.game.content.board_game.encounters.green_louse_pool import POOL


def test_green_louse_pool_has_both_source_patterns():
    assert [variant.key for variant in POOL.variants] == [
        "BGGreenLouse_1W2", "BGGreenLouse_21W"]
