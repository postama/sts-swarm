"""Champ; source: BoardGame.java addMonster and BGChamp.java.

The source reward row uses the unprefixed key.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.champ import make_champ


def make_champ_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Champ", (make_champ(ascension),), (0,),
        ENCOUNTER_REWARDS["Champ"],
    )


ENCOUNTER = make_champ_encounter()
