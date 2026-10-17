"""Collector; source: BoardGame.java addMonster and BGTheCollector.java.

The source reward row uses the unprefixed key.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.the_collector import make_the_collector


def make_collector_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Collector", (make_the_collector(ascension),), (0,),
        ENCOUNTER_REWARDS["Collector"],
    )


ENCOUNTER = make_collector_encounter()
