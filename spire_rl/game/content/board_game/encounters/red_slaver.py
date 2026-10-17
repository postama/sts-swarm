"""Red Slaver; source: BoardGame.java addMonster DV3 registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import RED_SLAVER


ENCOUNTER = EncounterDefinition(
    "BoardGame:Red Slaver", (RED_SLAVER,), (0,),
    ENCOUNTER_REWARDS["BoardGame:Red Slaver"],
)
