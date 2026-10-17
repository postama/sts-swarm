"""A7 Exploder and Friends; source: BoardGame.java addMonster registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import EXPLODER
from ..enemies.repulsor import make_repulsor
from .spiker_pool import POOL as SPIKER_POOL


ENCOUNTER = EncounterDefinition(
    "BoardGame:A7 Exploder and Friends",
    (EXPLODER, make_repulsor("3D"),
     SPIKER_POOL.variants[0], SPIKER_POOL.variants[0]),
    (0, 0, 0, 0),
    ENCOUNTER_REWARDS["BoardGame:A7 Exploder and Friends"],
    (None, None, SPIKER_POOL, SPIKER_POOL),
)
