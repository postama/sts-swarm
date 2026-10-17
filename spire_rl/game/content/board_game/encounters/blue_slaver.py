"""Blue Slaver; source: BoardGame.java addMonster W3D registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.blue_slaver import make_blue_slaver


ENCOUNTER = EncounterDefinition(
    "BoardGame:Blue Slaver", (make_blue_slaver("W3D"),), (0,),
    ENCOUNTER_REWARDS["BoardGame:Blue Slaver"],
)
