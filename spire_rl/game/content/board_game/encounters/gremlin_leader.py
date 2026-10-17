"""Gremlin Leader; source: BoardGame.java addMonster registration.

The source's two zero-HP placeholders are represented by the leader's two
fixed summon slots at combat start.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.gremlin_leader import make_gremlin_leader


def make_gremlin_leader_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Gremlin Leader", (make_gremlin_leader(ascension),), (0,),
        ENCOUNTER_REWARDS["BoardGame:Gremlin Leader"],
    )


ENCOUNTER = make_gremlin_leader_encounter()
