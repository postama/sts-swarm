"""Orb Walker v2.3; source: BoardGame.java addMonster registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.orb_walker import make_orb_walker


ENCOUNTER = EncounterDefinition(
    "BoardGame:Orb Walker v2.3",
    (make_orb_walker("23"),), (0,),
    ENCOUNTER_REWARDS["BoardGame:Orb Walker v2.3"],
)
