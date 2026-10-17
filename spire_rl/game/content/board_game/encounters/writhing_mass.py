"""Writhing Mass; source: BoardGame.java addMonster registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import WRITHING_MASS


ENCOUNTER = EncounterDefinition(
    "BoardGame:Writhing Mass", (WRITHING_MASS,), (0,),
    ENCOUNTER_REWARDS["BoardGame:Writhing Mass"],
)
