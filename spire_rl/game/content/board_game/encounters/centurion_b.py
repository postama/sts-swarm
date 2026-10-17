"""Centurion B; source: BoardGame.java addMonster registration.

Centurion uses 3B; the Healer shares the City pool with Centurion A.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.centurion import make_centurion
from .healer_pool import POOL as HEALER_POOL


ENCOUNTER = EncounterDefinition(
    "BoardGame:Centurion B",
    (make_centurion("3B"), HEALER_POOL.variants[0]), (0, 0),
    ENCOUNTER_REWARDS["BoardGame:Centurion B"],
    (None, HEALER_POOL),
)
