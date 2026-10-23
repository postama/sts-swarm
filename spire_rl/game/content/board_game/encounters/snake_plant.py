"""Snake Plant; source: BoardGame.java addMonster registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.snake_plant import make_snake_plant


def make_snake_plant_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:SnakePlant", (make_snake_plant(ascension),), (0,),
        ENCOUNTER_REWARDS["BoardGame:SnakePlant"],
    )


ENCOUNTER = make_snake_plant_encounter()
