"""Snecko; source: BoardGame.java addMonster registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import SNECKO


ENCOUNTER = EncounterDefinition(
    "BoardGame:Snecko", (SNECKO,), (0,),
    ENCOUNTER_REWARDS["BoardGame:Snecko"],
)
