"""Shield and Spear; source: BoardGame.java addMonster registration.

The source registers Spear first and Shield second; their Different Rows
mechanic makes them occupy separate rows.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import SPIRE_SHIELD, SPIRE_SPEAR


ENCOUNTER = EncounterDefinition(
    "BoardGame:Shield and Spear", (SPIRE_SPEAR, SPIRE_SHIELD), (0, 1),
    ENCOUNTER_REWARDS["BoardGame:Shield and Spear"],
)
