"""Looter (Hard); source: BoardGame.java addMonster registration.

The hard-mode Looter is paired with Mugger; both begin with Thievery.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import MUGGER
from ..enemies.looter import make_looter


ENCOUNTER = EncounterDefinition(
    "BoardGame:Looter (Hard)", (make_looter(hardmode=True), MUGGER), (0, 0),
    ENCOUNTER_REWARDS["BoardGame:Looter (Hard)"],
)
