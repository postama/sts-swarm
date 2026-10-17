"""Chosen and Cultist; source: BoardGame.java addMonster registration.

The Chosen has 14 HP and the Cultist retains its Ritual opening.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import CHOSEN, CULTIST


ENCOUNTER = EncounterDefinition(
    "BoardGame:Chosen and Cultist", (CHOSEN, CULTIST), (0, 0),
    ENCOUNTER_REWARDS["BoardGame:Chosen and Cultist"],
)
