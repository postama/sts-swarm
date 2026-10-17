"""The Heart; source: BoardGame.java and BGCorruptHeart.java.

The mod's reward row uses the unprefixed key.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.corrupt_heart import make_corrupt_heart


def make_heart_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:The Heart", (make_corrupt_heart(ascension),), (0,),
        ENCOUNTER_REWARDS["The Heart"],
    )


ENCOUNTER = make_heart_encounter()
