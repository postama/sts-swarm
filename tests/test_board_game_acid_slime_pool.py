"""The source's four medium Acid Slime patterns form one physical pool."""

from spire_rl.game.content.board_game.encounters.acid_slime_pool import POOL


def test_medium_acid_slime_pool_matches_source_patterns():
    assert [variant.key for variant in POOL.variants] == [
        "BGAcidSlime_M_CAL", "BGAcidSlime_M_LCA",
        "BGAcidSlime_M_ALC", "BGAcidSlime_M_LAC",
    ]
