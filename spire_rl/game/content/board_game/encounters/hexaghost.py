"""Hexaghost; source: BoardGame.java and BGHexaghost.java.

The source reward row uses the unprefixed key.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.hexaghost import make_hexaghost


def make_hexaghost_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Hexaghost", (make_hexaghost(ascension),), (0,),
        ENCOUNTER_REWARDS["Hexaghost"],
    )


ENCOUNTER = make_hexaghost_encounter()
