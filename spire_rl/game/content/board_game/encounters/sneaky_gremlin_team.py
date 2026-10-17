"""Sneaky Gremlin Team; source: BoardGame.java addMonster registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import SNEAKY_GREMLIN_LEADER


ENCOUNTER = EncounterDefinition(
    "BoardGame:Sneaky Gremlin Team", (SNEAKY_GREMLIN_LEADER,), (0,),
    ENCOUNTER_REWARDS["BoardGame:Sneaky Gremlin Team"],
)
