"""Taskmaster trio; source: BoardGame.java addMonster registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import RED_SLAVER
from ..enemies.blue_slaver import make_blue_slaver
from ..enemies.taskmaster import make_taskmaster


def make_taskmaster_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Taskmaster",
        (make_blue_slaver("W2d"), make_taskmaster(ascension), RED_SLAVER),
        (0, 0, 0),
        ENCOUNTER_REWARDS["BoardGame:Taskmaster"],
    )


ENCOUNTER = make_taskmaster_encounter()
