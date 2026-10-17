"""Solo Spheric Guardian; source: BoardGame.java addMonster registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import SPHERIC_GUARDIAN


ENCOUNTER = EncounterDefinition(
    "BoardGame:SphericGuardian", (SPHERIC_GUARDIAN,), (0,),
    ENCOUNTER_REWARDS["BoardGame:SphericGuardian"],
)
