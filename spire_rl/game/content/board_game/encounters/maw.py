"""Maw; source: BoardGame.java addMonster and BGMaw.java ascension rules."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.maw import make_maw


def make_maw_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Maw", (make_maw(ascension),), (0,),
        ENCOUNTER_REWARDS["BoardGame:Maw"],
    )


ENCOUNTER = make_maw_encounter()
