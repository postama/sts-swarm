"""Shelled Parasite; source: BoardGame.java addMonster registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.shelled_parasite import make_shelled_parasite


def make_shelled_parasite_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Shelled Parasite",
        (make_shelled_parasite(ascension),), (0,),
        ENCOUNTER_REWARDS["BoardGame:Shelled Parasite"],
    )


ENCOUNTER = make_shelled_parasite_encounter()
