"""Giant Head; source: BoardGame.java addMonster and BGGiantHead.java."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.giant_head import make_giant_head


def make_giant_head_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Giant Head", (make_giant_head(ascension),), (0,),
        ENCOUNTER_REWARDS["BoardGame:Giant Head"],
    )


ENCOUNTER = make_giant_head_encounter()
