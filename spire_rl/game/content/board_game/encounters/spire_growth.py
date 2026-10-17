"""Spire Growth; source: BoardGame.java addMonster registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import SPIRE_GROWTH


ENCOUNTER = EncounterDefinition(
    "BoardGame:Spire Growth", (SPIRE_GROWTH,), (0,),
    ENCOUNTER_REWARDS["BoardGame:Spire Growth"],
)
