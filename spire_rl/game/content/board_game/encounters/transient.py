"""Transient; source: BoardGame.java addMonster and MonsterGroupRewardsList.java."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import TRANSIENT


ENCOUNTER = EncounterDefinition(
    "BoardGame:Transient", (TRANSIENT,), (0,),
    ENCOUNTER_REWARDS["BoardGame:Transient"],
)
