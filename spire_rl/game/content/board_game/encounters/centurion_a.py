"""Centurion A; source: BoardGame.java addMonster registration.

Centurion uses B3; the Healer draws from BGTheCity's shared pool.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.centurion import make_centurion
from .healer_pool import POOL as HEALER_POOL


ENCOUNTER = EncounterDefinition(
    "BoardGame:Centurion A",
    (make_centurion("B3"), HEALER_POOL.variants[0]), (0, 0),
    ENCOUNTER_REWARDS["BoardGame:Centurion A"],
    (None, HEALER_POOL),
)
