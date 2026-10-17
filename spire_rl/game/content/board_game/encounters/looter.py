"""Solo Looter; source: BoardGame.java addMonster and BGLooter.java."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.looter import make_looter


def make_looter_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Looter", (make_looter(ascension),), (0,),
        ENCOUNTER_REWARDS["BoardGame:Looter"],
    )


ENCOUNTER = make_looter_encounter()
