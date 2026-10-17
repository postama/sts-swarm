"""A7 Repulsor and Friends; source: BoardGame.java addMonster registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import EXPLODER, SPHERIC_GUARDIAN
from ..enemies.repulsor import make_repulsor


ENCOUNTER = EncounterDefinition(
    "BoardGame:A7 Repulsor and Friends",
    (make_repulsor("D3"), EXPLODER, SPHERIC_GUARDIAN),
    (0, 0, 0),
    ENCOUNTER_REWARDS["BoardGame:A7 Repulsor and Friends"],
)
