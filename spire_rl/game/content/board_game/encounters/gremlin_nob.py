"""Gremlin Nob; source: BoardGame.java addMonster and BGGremlinNob.java."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.gremlin_nob import make_gremlin_nob


def make_gremlin_nob_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Gremlin Nob", (make_gremlin_nob(ascension),), (0,),
        ENCOUNTER_REWARDS["BoardGame:Gremlin Nob"],
    )


ENCOUNTER = make_gremlin_nob_encounter()
