"""Angry Gremlin Team; source: BoardGame.java addMonster registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.angry_gremlin import LEADER


ENCOUNTER = EncounterDefinition(
    "BoardGame:Angry Gremlin Team", (LEADER,), (0,),
    ENCOUNTER_REWARDS["BoardGame:Angry Gremlin Team"],
)
