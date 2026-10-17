"""Snake Plant; source: BoardGame.java addMonster registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import SNAKE_PLANT


ENCOUNTER = EncounterDefinition(
    "BoardGame:SnakePlant", (SNAKE_PLANT,), (0,),
    ENCOUNTER_REWARDS["BoardGame:SnakePlant"],
)
