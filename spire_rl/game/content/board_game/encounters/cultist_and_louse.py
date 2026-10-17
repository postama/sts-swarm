"""Cultist and Louse; source: BoardGame.java addMonster registration.

The Green Louse uses the same BGExordium pool as the Two Louse encounter.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import CULTIST
from .green_louse_pool import POOL as GREEN_LOUSE_POOL


ENCOUNTER = EncounterDefinition(
    "BoardGame:Cultist and Louse",
    (CULTIST, GREEN_LOUSE_POOL.variants[0]), (0, 0),
    ENCOUNTER_REWARDS["BoardGame:Cultist and Louse"],
    (None, GREEN_LOUSE_POOL),
)
