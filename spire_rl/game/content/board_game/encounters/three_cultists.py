"""Three Cultists; source: BoardGame.java addMonster registration.

The source's talk flag changes dialogue only. All three use the same
BGCultist gameplay definition.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import CULTIST


ENCOUNTER = EncounterDefinition(
    "BoardGame:3 Cultists", (CULTIST, CULTIST, CULTIST), (0, 0, 0),
    ENCOUNTER_REWARDS["BoardGame:3 Cultists"],
)
