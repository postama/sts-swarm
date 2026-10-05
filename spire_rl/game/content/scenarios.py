"""Default combat setup; runtime values are created from this data."""

from ..definitions import ScenarioDefinition


STARTER_COMBAT = ScenarioDefinition(
    deck=("strike", "strike", "defend", "defend", "heavy_strike"),
    player_hp=30,
    enemy_hp=30,
    enemy_attack=7,
    max_energy=3,
    hand_size=3,
)
