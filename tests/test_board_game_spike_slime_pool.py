"""The medium Spike Slime pool preserves all source patterns."""

from spire_rl.game.content.board_game.encounters.spike_slime_pool import POOL


def test_medium_spike_slime_pool_matches_source_patterns():
    assert [variant.key for variant in POOL.variants] == [
        "BGSpikeSlime_M_2DV", "BGSpikeSlime_M_V2D",
        "BGSpikeSlime_M_DV2", "BGSpikeSlime_M_VD2",
    ]
