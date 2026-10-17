"""Time Eater; source: BoardGame.java and MonsterGroupRewardsList.java.

The mod's reward row uses the unprefixed key.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.time_eater import make_time_eater


def make_time_eater_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Time Eater", (make_time_eater(ascension),), (0,),
        ENCOUNTER_REWARDS["Time Eater"],
    )


ENCOUNTER = make_time_eater_encounter()
