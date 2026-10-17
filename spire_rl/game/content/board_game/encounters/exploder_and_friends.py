"""Exploder and Friends; source: BoardGame.java addMonster registration.

The group has an Exploder, fixed 3D Repulsor, and pooled Spiker.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import EXPLODER
from ..enemies.repulsor import make_repulsor
from .spiker_pool import POOL as SPIKER_POOL


ENCOUNTER = EncounterDefinition(
    "BoardGame:Exploder and Friends",
    (EXPLODER, make_repulsor("3D"), SPIKER_POOL.variants[0]),
    (0, 0, 0),
    ENCOUNTER_REWARDS["BoardGame:Exploder and Friends"],
    (None, None, SPIKER_POOL),
)
