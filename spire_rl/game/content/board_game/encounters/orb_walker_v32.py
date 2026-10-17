"""Orb Walker v3.2; source: BoardGame.java addMonster registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.orb_walker import make_orb_walker


ENCOUNTER = EncounterDefinition(
    "BoardGame:Orb Walker v3.2",
    (make_orb_walker("32"),), (0,),
    ENCOUNTER_REWARDS["BoardGame:Orb Walker v3.2"],
)
