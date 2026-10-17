"""Three Byrds; source: BoardGame.java addMonster registration.

The first Byrd is fixed at 5 HP with 1S3; the next two draw distinct
patterns from BGTheCity's shared three-pattern pool.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.byrd import VARIANTS
from .byrd_pool import POOL as BYRD_POOL


ENCOUNTER = EncounterDefinition(
    "BoardGame:3 Byrds",
    (VARIANTS[3], BYRD_POOL.variants[0], BYRD_POOL.variants[0]),
    (0, 0, 0),
    ENCOUNTER_REWARDS["BoardGame:3 Byrds"],
    (None, BYRD_POOL, BYRD_POOL),
)
