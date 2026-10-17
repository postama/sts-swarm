"""The Guardian; source: BoardGame.java and BGTheGuardian.java.

The source reward row uses the unprefixed key.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.the_guardian import make_the_guardian


def make_guardian_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:TheGuardian", (make_the_guardian(ascension),), (0,),
        ENCOUNTER_REWARDS["The Guardian"],
    )


ENCOUNTER = make_guardian_encounter()
