"""Solo Cultist; source: BoardGame.java addMonster(BGCultist.ID)."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import CULTIST


ENCOUNTER = EncounterDefinition(
    "BGCultist", (CULTIST,), (0,), ENCOUNTER_REWARDS["BGCultist"],
)
